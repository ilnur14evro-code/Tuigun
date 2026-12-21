import argparse, contextlib, fcntl, os, random, selectors, signal, sys, time, math, statistics, json
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from policy import Learner,store
from memory import Mind
from advisor import Advisor
from runtime import World,Monitor,Screen,report,replay,rss

def arguments():
    p=argparse.ArgumentParser()
    p.add_argument('mode',choices=['watch','train','hybrid','evaluate','check-qwen','replay','reset'])
    p.add_argument('--profile',type=str.lower,choices=['auto','low','balanced','high'],default='auto')
    p.add_argument('--agents',choices=['auto','0','1','2','3','4','8'])
    p.add_argument('--llm',choices=['qwen','off'],default='off')
    p.add_argument('--no-llm',dest='llm',action='store_const',const='off')
    p.add_argument('--model',default=os.getenv('TUIGUN_MODEL','~/.tuigun-ai/qwen.gguf'))
    p.add_argument('--interval',type=int,default=128)
    p.add_argument('--steps',type=int,default=0,help='total transitions, 0 until stopped')
    p.add_argument('--limit',type=int,default=2048)
    p.add_argument('--episode',type=int)
    p.add_argument('--scenario',choices=['endless','day','signal'],default='endless')
    p.add_argument('--checkpoint',choices=['latest'])
    p.add_argument('--suite',type=int,choices=[1,2,3],default=2)
    p.add_argument('--seeds',type=int,default=3)
    p.add_argument('--tps',type=float,default=0,help='limit steps per worker per second')
    p.add_argument('--strict-discovery',action='store_true',default=True)
    a=p.parse_args()
    if not (1<=a.limit<=100000 and a.steps>=0 and 1<=a.seeds<=100 and a.interval>0 and 0<=a.tps<=1000):p.error('invalid limit')
    if a.profile=='auto':
        mb=os.sysconf('SC_PHYS_PAGES')*os.sysconf('SC_PAGE_SIZE')//1048576
        a.profile='low' if mb<4000 or (os.cpu_count() or 1)<=4 else 'balanced'
    agents,batch,a.cap,rate={'low':(1,8,1024,10),'balanced':(2,16,4096,30),'high':(4,32,8192,0)}[a.profile]
    a.tps=a.tps or rate
    a.batch=batch
    a.agents=0 if a.mode=='watch' else agents if a.agents in (None,'auto') else int(a.agents)
    return a

class Session:
    def __init__(self,l,args,screen):
        self.l=l;self.a=args;self.screen=screen
        self.mon=Monitor()
        self.advisor=Advisor(args)
        self.sel=selectors.DefaultSelector()
        self.work={}
        self.selected=0
        self.pause=False;self.speed=2
        self.stop=False;self.count=0;self.single=False;self.refresh=0
        self.gap=[.8,.4,.2,.08,.02]
        self.writer=ThreadPoolExecutor(max_workers=1)
        self.saving=None
        self.last_report=None
        self.until=0
    def checkpoint(self,final=False):
        if self.saving:
            if not final and not self.saving.done():return
            self.saving.result()
        if 0 in self.work and self.work[0][1]:
            self.l.recent=list(self.work[0][1].short)
        # Freeze in the learner thread. Only immutable bytes cross threads.
        if final:
            self.writer.shutdown()
            self.l.save()
        else:self.saving=self.writer.submit(self.l.write,*self.l.freeze())
    def spawn(self,i):
        st=self.l.stats
        seed=(19840614+104729*st['next_seed'])%800000000
        st['next_seed']+=1
        w=World(seed,self.a.scenario)
        self.work[i]=[w,None,0,0]
        self.sel.register(w.proc.stdout,selectors.EVENT_READ,i)
    def retire(self,i,reason):
        w,m,_,_=self.work.pop(i)
        self.sel.unregister(w.proc.stdout)
        w.close()
        if m and m.turn:
            obj=report(self.l,m,reason,i==0)
            if self.screen and i==self.selected and not reason:
                self.last_report=obj
                self.until=time.monotonic()+1.6
                self.paint()
            if i==0 and not self.screen:
                print(obj['episode'],obj['result'],obj['cause'],m.turn,round(m.score,2),flush=True)
    def key(self,k):
        if k=='0':self.stop=True
        elif k=='p':self.pause=not self.pause
        elif k=='n' and self.pause:self.single=True
        elif k in ('+','='):self.speed=min(4,self.speed+1)
        elif k=='-':self.speed=max(0,self.speed-1)
        elif k=='s':self.checkpoint()
        elif k=='r':self.retire(self.selected,'RESTART');self.spawn(self.selected)
        elif k=='\t':self.selected=(self.selected+1)%len(self.work)
        elif k in ('m','d'):
            panel=1 if k=='d' else 2
            self.screen.panel=0 if self.screen.panel==panel else panel
    def receive(self,i):
        entry=self.work[i]
        w,m,_,sent=entry
        obs=w.read()
        if not m:
            m=Mind(obs,self.l.knowledge,random.Random(self.l.rng.getrandbits(64)),self.a.limit)
            entry[1]=m
            if self.advisor.status not in ('OFF','MISSING'):
                for idea in reversed(self.l.hypotheses):
                    if idea.get('context')==m.context and idea['support']>=idea['against']:
                        m.advice=dict(idea,until=12)
                        break
            m.action=-1;m.value=0.
        else:
            self.mon.latency=(time.monotonic()-sent)*1000
            self.l.remember(*m.finish(obs))
            self.count+=1
            self.mon.tick(1 if i==self.selected else 2)
            if self.l.stats['steps']%4==0 and len(self.l.replay)>=self.a.batch:
                now=time.monotonic();self.l.update(self.a.batch)
                self.mon.train_ms=(time.monotonic()-now)*1000;self.mon.tick(3)
            if self.l.stats['steps']%1024==0:self.checkpoint()
            self.advisor.request(m,self.count)
            if m.end!='RUN':
                self.retire(i,None)
                if not self.done():self.spawn(i)
                return
        entry[3]=0
        if self.screen and i==self.selected:self.paint()
    def paint(self):
        if self.last_report and time.monotonic()<self.until:
            d=self.last_report
            self.screen.put(['EPISODE REPORT #'+str(d['episode']),d['result'],d['cause'],
                'Minutes '+str(d['minutes']),'Turns '+str(d['turns']),'Visited '+str(d['visited']),
                'Discoveries '+str(d['discoveries']),'Reward '+str(d['reward'])])
            return
        if self.selected in self.work and self.work[self.selected][1]:
            self.screen.show(self.work[self.selected][1],self.l,self.mon,self.advisor,
                             self.selected,len(self.work),self.pause,self.speed)
    def done(self):
        return self.stop or (self.a.steps and self.count>=self.a.steps)
    def run(self):
        start=time.monotonic()
        try:
            for i in range(self.a.agents+1):self.spawn(i)
            while not self.done():
                self.advisor.poll(self.l.hypotheses)
                if self.screen:
                    key=self.screen.key(0)
                    if key:self.key(key);self.paint()
                if self.done():break
                wait=.04
                now=time.monotonic()
                self.mon.update()
                if self.screen and now>=self.refresh:
                    self.refresh=now+1
                    self.paint()
                for i,entry in self.work.items():
                    w,m,due,sent=entry
                    if i==self.selected and now<self.until:continue
                    if not m or sent or self.pause and not (self.single and i==self.selected):continue
                    if now<due and not self.single:
                        wait=min(wait,due-now);continue
                    epsilon=max(.04,.65*math.exp(-self.l.stats['steps']/12000))
                    if i:epsilon=min(.95,epsilon+.08*i)
                    w.send(m.choose(self.l,epsilon))
                    delay=1/self.a.tps if self.a.tps else 0
                    if self.screen and i==self.selected:delay=max(delay,self.gap[self.speed])
                    entry[2:]=[now+delay,now]
                    if self.single:self.single=False
                for event,_ in self.sel.select(wait):
                    self.receive(event.data)
                    if self.done():break
        finally:
            self.advisor.close()
            for i in sorted(self.work,reverse=True):self.retire(i,'STOP')
            self.sel.close()
            self.checkpoint(True)
        print('steps',self.count,'steps/s',round(self.count/max(.001,time.monotonic()-start),1),
              'Qwen',self.advisor.status,'snapshot',self.l.stats['version'],
              'Adam',self.l.stats['updates'],'loss',self.l.stats['loss'],'peak MiB',rss())

def evaluate(l,a):
    # All variants see identical held-out seeds. No gradient, checkpoint,
    # knowledge or optimizer writes. No shared mutable traces across runs.
    original=l.model()
    for style in ['random','fresh','trained','memory','qwen']:
        advisor=Advisor(a)
        if style=='qwen' and advisor.status!='IDLE':
            print('qwen SKIP',advisor.status);continue
        model=l
        records=[];steps=0;start=time.monotonic()
        progress=sys.stderr.isatty()
        if progress:
            print(f'[{style}] 0/{a.seeds} worlds',file=sys.stderr,flush=True)
        next_update=start+5
        try:
            for i in range(a.seeds):
                w=World(900000000+10000000*a.suite+i,a.scenario)
                try:
                    m=Mind(w.read(),l.knowledge,random.Random(1717+i),a.limit,
                           'memory' if style in ('memory','qwen') else style)
                    while m.end=='RUN':
                        w.send(m.choose(model,1 if style=='random' else 0))
                        m.finish(w.read(),False);steps+=1
                        if progress and time.monotonic()>=next_update:
                            now=time.monotonic()
                            print(f'[{style}] world {i+1}/{a.seeds}, '
                                  f'turn {m.turn}/{a.limit}, {now-start:.0f}s elapsed',
                                  file=sys.stderr,flush=True)
                            next_update=now+5
                        if style=='qwen':
                            advisor.request(m,steps);advisor.poll([])
                    records.append((m.v[30],m.end,len(m.visited),m.errors,len(m.objects),m.turn))
                    if progress:
                        print(f'[{style}] {i+1}/{a.seeds} worlds complete, '
                              f'{m.end} after {m.turn} turns',file=sys.stderr,flush=True)
                finally:w.close()
        finally:advisor.close()
        if style=='qwen' and not advisor.valid:
            print('qwen SKIP no validated reply');continue
        mean=lambda j:round(statistics.mean(r[j] for r in records),3)
        print(json.dumps(dict(policy=style,seeds=a.seeds,minutes=mean(0),
            median=statistics.median(r[0] for r in records),success=sum(r[1]=='SUCCESS' for r in records)/a.seeds,
            cells=mean(2),repeat_errors=mean(3),objects=mean(4),
            cells_per_step=round(sum(r[2] for r in records)/steps,4),
            tps=round(steps/(time.monotonic()-start),2),peak_MiB=rss(),results=records)),flush=True)
    if original!=l.model():raise RuntimeError('evaluation mutated learner')

def check_qwen(a):
    # No learner, lock, profile or checkpoint. Use the same observation path as play.
    a.llm='qwen'
    advisor=Advisor(a)
    if advisor.status=='MISSING':
        missing=[]
        if not advisor.binary:missing.append('llama-cli')
        if not advisor.model.is_file():missing.append(str(advisor.model))
        sys.exit('QWEN MISSING '+' '.join(missing)+'; run bash install.sh --qwen')
    print('QWEN probing offline, timeout 45s ...',flush=True)
    w=World(33,'endless')
    try:
        mind=Mind(w.read(),{},random.Random(1),32)
    finally:
        w.close()
    try:
        advisor.request(mind,0)
        history=[]
        advisor.poll(history)
        while advisor.job:
            time.sleep(.05)
            advisor.poll(history)
        if not advisor.valid:
            sys.exit('QWEN '+advisor.status+' '+advisor.detail)
        print('QWEN OK validated=1 latency=%.2fs'%advisor.latency)
    finally:
        advisor.close()

def main():
    a=arguments()
    if a.mode=='check-qwen':return check_qwen(a)
    home=Path(os.environ.get('TUIGUN_DATA','~/.tuigun-ai')).expanduser()
    home.mkdir(mode=0o700,parents=True,exist_ok=True)
    with (home/'lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        if a.mode=='replay':return replay(home,a.episode)
        if a.mode=='reset':
            if input('Delete learning history? Type RESET: ')=='RESET':
                for p in home.iterdir():
                    if p.name in ('ddqn.0','ddqn.1','latest.json') or p.match('episode-[0-9][0-9].json'):p.unlink()
            return
        l=Learner(home,a.cap)
        l.load(a.mode=='evaluate' or bool(a.checkpoint))
        if a.mode=='evaluate':
            if not l.stats['updates']:raise ValueError('Train at least one batch first')
            return evaluate(l,a)
        store(home/'settings.json',dict(version=1,profile=a.profile,agents=a.agents,tps=a.tps,
             limit=a.limit,scenario=a.scenario,llm=a.llm,interval=a.interval))
        with (contextlib.nullcontext() if a.mode=='train' else Screen()) as screen:
            session=Session(l,a,screen)
            def stop(*_):session.stop=True
            for sig in [signal.SIGINT,signal.SIGTERM,signal.SIGHUP]:signal.signal(sig,stop)
            session.run()
if __name__=='__main__':
    try:main()
    except BlockingIOError:sys.exit('Another trainer owns this profile')
    except (OSError,ValueError,RuntimeError,ArithmeticError) as e:
        try:
            path=Path(os.environ.get('TUIGUN_DATA','~/.tuigun-ai')).expanduser()
            store(path/'last-error.json',dict(version=1,message=str(e)[:500],time=time.time()))
        except OSError:pass
        sys.exit(str(e))
