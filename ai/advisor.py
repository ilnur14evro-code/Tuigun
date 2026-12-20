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
    def request(self,m,step):
        if self.status not in ('IDLE','BUSY','OK'):return
        if m.end=='RUN' and step-self.last<min(16,self.period):return
        if not (m.novel or m.loops>=32 or m.critical==m.turn or m.end!='RUN' or step-self.last>=self.period):return
        self.last=step
        self.queue.append((m,summary(m)))
    def poll(self,history):
        if self.job:
            if self.job.poll() is None:
                if time.monotonic()-self.started>45 or self.output.tell()>65536:
                    self.close();self.status='TIMEOUT'
                return
            self.latency=round(time.monotonic()-self.started,2)
            self.output.seek(0)
            try:
                if self.job.returncode:
                    raise ValueError('llama-cli exit '+str(self.job.returncode))
                raw=self.output.read(65537)
                if len(raw)>65536:raise ValueError('oversized response')
                idea=parse_reply(raw.decode('utf8','strict'))
                idea.update(until=self.owner.turn+16,at=self.owner.turn,support=0,against=0)
                self.owner.advice=idea
                idea['context']=self.owner.context
                idea['result']=self.owner.end
                history.append(idea)
                del history[:-64]
                self.valid+=1
                self.status='OK'
            except (ValueError,TypeError,RecursionError) as error:
                self.detail=ascii(str(error)[:100])
                self.status='INVALID'
            self.output.close(); self.job=None
        if self.queue and self.status in ('OK','IDLE'):
            self.owner,data=self.queue.popleft()
            prompt=('Analyze anonymized episodes. Infer a testable link, review previous errors, '
                    'compress a lesson and propose a provisional goal. Return only one ASCII JSON line: '
                    'action integer 0..39, sign 1 or -1, hypothesis string and lesson string <=100 chars. '
                    'No other fields. /no_think '+json.dumps(data,separators=(',',':')))
            self.output=tempfile.TemporaryFile()
            self.started=time.monotonic()
            try:
                self.job=subprocess.Popen([self.binary,'-m',str(self.model),'--offline','--single-turn',
                       '--simple-io','--no-show-timings','--no-warmup','--color','off','--no-display-prompt','--json-schema',json.dumps(SCHEMA),'--reasoning','off','-t','2','-c','1536','-n','112','-p',prompt],
                       cwd=tempfile.gettempdir(),stdin=subprocess.DEVNULL,stdout=self.output,
                       stderr=subprocess.DEVNULL,env={k:os.environ[k] for k in
                           ('PATH','LD_LIBRARY_PATH','TMPDIR','PREFIX','LANG') if k in os.environ})
                self.status='BUSY'
            except OSError:
                self.output.close();self.status='ERROR'
    def close(self):
        if self.job:
            self.job.kill();self.job.wait();self.output.close();self.job=None
        self.queue.clear()
