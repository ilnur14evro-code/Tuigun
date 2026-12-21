"""One local, offline, single-turn CLI. No shell, tools, file prompts or commands."""
from collections import deque
import json, os, shutil, subprocess, tempfile, time
from pathlib import Path
from memory import tokenize

SCHEMA={"type":"object","properties":{
    "action":{"type":"integer","minimum":0,"maximum":39},
    "sign":{"enum":[-1,1]},
    "hypothesis":{"type":"string","maxLength":100},
    "lesson":{"type":"string","maxLength":100}},
    "additionalProperties":False,"required":["action","sign","hypothesis","lesson"]}

def strict_object(pairs):
    if len(dict(pairs))!=len(pairs):raise ValueError('duplicate field')
    return dict(pairs)

def validate(raw):
    obj=json.loads(raw,object_pairs_hook=strict_object)
    if type(obj)!=dict or set(obj)!={'action','sign','hypothesis','lesson'}:raise ValueError('schema')
    if type(obj['action'])!=int or not 0<=obj['action']<40:raise ValueError('action')
    if type(obj['sign'])!=int or obj['sign'] not in (-1,1):raise ValueError('sign')
    for k in ('hypothesis','lesson'):
        s=obj[k]
        if type(s)!=str or not 1<=len(s)<=120 or not s.isascii() or not s.isprintable():raise ValueError('text')
    return obj

def parse_reply(text):
    # Accept CLI banners and timing lines, including pretty-printed JSON.
    lines=text.splitlines()
    starts=[i for i,line in enumerate(lines) if line.lstrip().startswith('{')]
    ends=[i for i,line in enumerate(lines) if line.rstrip().endswith('}')]
    if len(starts)!=1 or not ends or ends[-1]<starts[0]:
        raise ValueError('expected one JSON object')
    return validate('\n'.join(lines[starts[0]:ends[-1]+1]))

def summary(m):
    # No seed, cause labels, raw map, source code, file path or system info.
    rows=list(m.short)[-10:]
    return dict(objects=tokenize(m.grid),recent=[[x['action'],x['gauges'][:8],x['reward']] for x in rows],
                state=m.end,critical=m.critical,goal=m.goal,
                facts=[[k,v[:2]] for k,v in list(m.db.items())[-5:]])

class Advisor:
    def __init__(self,args):
        self.binary=shutil.which(os.environ.get('TUIGUN_CLI','llama-cli'))
        self.model=Path(args.model).expanduser().resolve()
        self.status='OFF' if args.llm!='qwen' else ('IDLE' if self.binary and self.model.is_file() else 'MISSING')
        self.period=args.interval
        self.queue=deque(maxlen=3)
        self.job=None
        self.last=-self.period
        self.latency=0
        self.valid=0
        self.detail=''
        self.compact=False
        self.failures=0
        self.retry_at=0.0
    def _recover(self):
        if self.status in ('INVALID','TIMEOUT','ERROR') and time.monotonic()>=self.retry_at:
            self.status='IDLE'

    def _fault(self,status):
        self.status=status
        self.failures+=1
        self.retry_at=time.monotonic()+min(60,2**min(self.failures,5))

    def request(self,m,step):
        self._recover()
        if self.status not in ('IDLE','BUSY','OK'):return
        if m.end=='RUN' and step-self.last<min(16,self.period):return
        if not (m.novel or m.loops>=32 or m.critical==m.turn or m.end!='RUN' or step-self.last>=self.period):return
        self.last=step
        self.queue.append((m,summary(m),m.turn,m.context,m.end))
    def poll(self,history):
        self._recover()
        if self.job:
            if self.job.poll() is None:
                if time.monotonic()-self.started>45 or self.output.tell()>65536 or self.errors.tell()>1048576:
                    self.close();self._fault('TIMEOUT')
                return
            self.latency=round(time.monotonic()-self.started,2)
            self.output.seek(0)
            try:
                if self.job.returncode:
                    # Keep diagnostics separate from model JSON. Never print control codes.
                    self.errors.seek(max(0,self.errors.tell()-4096))
                    err=self.errors.read(4096) or self.output.read(1024)
                    msg=err.decode('utf8','replace').strip()
                    lines=msg.splitlines()
                    relevant=[line for line in lines if any(word in line.lower()
                              for word in ('error','invalid','unknown','failed','cannot','unsupported'))]
                    detail=' | '.join((relevant or lines)[-3:])
                    self.detail='llama-cli exit %d %s'%(self.job.returncode,ascii(detail[:420]))
                    if not self.compact and any(word in msg.lower() for word in
                            ('invalid argument','unknown argument','unknown option','unrecognized option',
                             'unrecognised option','unexpected argument','unknown flag')):
                        self.compact=True
                        self._release()
                        self._launch()
                        return
                    self._fault('ERROR')
                    self._release()
                    return
                raw=self.output.read(65537)
                if len(raw)>65536:raise ValueError('oversized response')
                idea=parse_reply(raw.decode('utf8','strict'))
                idea.update(until=self.request_turn+16,at=self.request_turn,support=0,against=0)
                idea['context']=self.request_context
                idea['result']=self.request_end
                # A completed answer belongs to its request-time context, never
                # to a different turn, state, world, or deceased agent.
                if (self.owner.end=='RUN' and self.owner.context==self.request_context
                        and self.request_turn<=self.owner.turn<idea['until']):
                    self.owner.advice=idea
                    history.append(idea)
                    del history[:-64]
                self.valid+=1
                self.failures=0
                self.status='OK'
            except (ValueError,TypeError,RecursionError) as error:
                self.detail=ascii(str(error)[:100])
                self._fault('INVALID')
            self._release()
        if self.queue and self.status in ('OK','IDLE'):
            self.owner,self.data,self.request_turn,self.request_context,self.request_end=self.queue.popleft()
            self.started=time.monotonic()
            self._launch()

    def _launch(self):
        prompt=('Analyze anonymized episodes. Infer a testable link, review previous errors, '
                'compress a lesson and propose a provisional goal. Return only one ASCII JSON line: '
                'action integer 0..39, sign 1 or -1, hypothesis string and lesson string <=100 chars. '
                'No other fields. /no_think '+json.dumps(self.data,separators=(',',':')))
        # Keep local-only inference and structured output even on older CLI builds.
        options=[] if self.compact else ['--simple-io','--no-show-timings','--no-warmup',
                    '--color','off','--no-display-prompt','--reasoning','off']
        cmd=[self.binary,'-m',str(self.model),'--offline','--single-turn',*options,
             '--json-schema',json.dumps(SCHEMA),'-t','2','-c','1536','-n','112','-p',prompt]
        self.output=tempfile.TemporaryFile()
        self.errors=tempfile.TemporaryFile()
        try:
            self.workdir=tempfile.TemporaryDirectory(prefix='tuigun-cli-')
            env={k:os.environ[k] for k in ('PATH','LD_LIBRARY_PATH','TMPDIR',
                'PREFIX','LANG','ANDROID_ROOT','ANDROID_DATA','ANDROID_RUNTIME_ROOT',
                'ANDROID_TZDATA_ROOT','ANDROID_I18N_ROOT') if k in os.environ}
            env.update(HOME=self.workdir.name,XDG_CACHE_HOME=self.workdir.name,NO_COLOR='1')
            self.job=subprocess.Popen(cmd,cwd=self.workdir.name,stdin=subprocess.DEVNULL,
                  stdout=self.output,stderr=self.errors,env=env)
            self.status='BUSY'
        except OSError as error:
            self.detail=ascii(str(error)[:200])
            self._release()
            self._fault('ERROR')

    def _release(self):
        self.output.close()
        self.errors.close()
        if getattr(self,'workdir',None):self.workdir.cleanup()
        self.job=None

    def close(self):
        if self.job:
            self.job.kill()
            self.job.wait()
            self._release()
        self.queue.clear()
