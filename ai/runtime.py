import os, sys, time, subprocess, resource, json, statistics, shutil, termios, tty, select
from collections import deque
from policy import HERE,store
from memory import parse

class World:
    def __init__(self,seed,scenario):
        self.seed=seed
        self.proc=subprocess.Popen(['bash','core/environment.sh',scenario],cwd=HERE.parent,
            env=dict(os.environ,WORLD_SEED=str(seed)),stdin=subprocess.PIPE,stdout=subprocess.PIPE,
            text=True,encoding='ascii',bufsize=1)
    def send(self,a):
        self.proc.stdin.write(str(a)+'\n'); self.proc.stdin.flush()
    def read(self):
        line=self.proc.stdout.readline()
        if not line:raise RuntimeError('simulation stopped: '+str(self.proc.poll()))
        return parse(line)
    def close(self):
        if self.proc.poll() is None:self.proc.terminate()
        try:self.proc.wait(timeout=1)
        except subprocess.TimeoutExpired:self.proc.kill();self.proc.wait()
        self.proc.stdin.close();self.proc.stdout.close()

class Monitor:
    def __init__(self):
        self.at=time.monotonic()
        self.count=[0]*4
        self.rates=[0.]*4
        self.latency=0
        self.train_ms=0
    def tick(self,j):
        self.count[j]+=1
        self.update()
    def update(self):
        now=time.monotonic()
        if now-self.at>=1:
            self.rates=[x/(now-self.at) for x in self.count]
            self.count=[0]*4
            self.at=now

def rss():
    return resource.getrusage(resource.RUSAGE_SELF).ru_maxrss//1024

class Screen:
    def __init__(self):
        self.prev=[]
        self.size=None
        self.panel=0
    def __enter__(self):
        if not (sys.stdin.isatty() and sys.stdout.isatty()):raise ValueError('Interactive terminal required')
        self.saved=termios.tcgetattr(0)
        tty.setcbreak(0)
        print('\033[?1049h\033[?25l',end='',flush=True)
        return self
    def __exit__(self,*args):
        termios.tcsetattr(0,termios.TCSADRAIN,self.saved)
        print('\033[?25h\033[?1049l',end='',flush=True)
    def key(self,delay):
        if not select.select([0],[],[],delay)[0]:return ''
        return os.read(0,1).decode('ascii','ignore').lower()
    def put(self,rows):
        w,h=shutil.get_terminal_size()
        wipe=self.size!=(w,h)
        self.size=w,h
        w=min(w,120);h=min(h,48)
        rows=[s[:w].ljust(w) for s in rows[:h]]+[' '*w]*max(0,h-len(rows))
        parts=['\033[2J'] if wipe else []
        for i,s in enumerate(rows):
            if wipe or i>=len(self.prev) or s!=self.prev[i]:parts.extend([f'\033[{i+1};1H',s])
        if parts:print(''.join(parts),end='',flush=True)
        self.prev=rows
    def show(self,m,l,mon,advisor,index,count,pause,speed):
        w,h=shutil.get_terminal_size()
        w=min(w,120);h=min(h,48)
        s=l.stats
        fps,tps,bg,updates=mon.rates
        v=m.v
        lines=[f'FPS {fps:.1f} TPS {tps:.1f} BG {bg:.1f}',
               f'#{index}/{count} T{m.turn} D{v[30]//1440} '+('PAUSE' if pause else f'x{speed+1}')+f' R{m.score:.1f}']
        if self.panel==1:
            lives=s['lives'] or [0]
            lines+= [f"Episodes {s['episodes']} last 512",f'Minutes avg {statistics.mean(lives):.1f}',
                f'Median {statistics.median(lives)} Max {max(lives)}',
                f"Adam {s['updates']} {updates:.1f}/s",f"Loss {str(s['loss'])[:9]} V {m.value:.2f}",
                f"Replay {len(l.replay)} DB {len(l.knowledge)}",f'Peak learner {rss()} MiB',
                f'Env {mon.latency:.1f} Adam {mon.train_ms:.1f} ms',
                f'Qwen {advisor.status} OK:{advisor.valid} {advisor.latency}s']+[f'{k} {v}' for k,v in s['causes'].items()]
        elif self.panel==2:
            lines+=[f'Cells {len(m.cells)} Obj {len(m.objects)}',f'Goal {m.goal} Discover {m.discoveries}',
                    f'STM {len(m.short)} Events {len(m.events)}']
            for k,(a,b,paid,_) in list(m.db.items())[-8:]:
                lines.append(f'{k} +{a} -{b} {(a+1)/(a+b+2):.2f}')
            if m.advice:lines.append(m.advice['lesson'])
        else:
            height=max(1,min(9,h-7))
            for y in range((9-height)//2,(9-height)//2+height):
                lines.append(' '.join(m.grid[y*9:y*9+9]).center(w))
            lines+=[f'HP{v[0]} EN{v[3]} F{v[2]} W{v[1]} T{v[14]}',
                f'A{m.action} Goal {m.goal} Q:{advisor.status}',
                f"Gen {s['updates']//8} Life {s['episodes']}"]
        self.put(lines[:max(0,h-2)]+['P pause N step TAB agent +/-','D stats M mem S save R new 0'])
        mon.tick(0)

def report(l,m,reason=None,main=False):
    s=l.stats
    elapsed=m.v[30]
    kind='TRUNCATED' if reason else m.end
    cause=reason or m.cause
    s['episodes']+=1
    s['lives']=(s['lives']+[elapsed])[-512:]
    s['causes'][cause]=s['causes'].get(cause,0)+1
    obj=dict(format=1,episode=s['episodes'],minutes=elapsed,turns=m.turn,visited=len(m.visited),
        discoveries=m.discoveries,reward=round(m.score,2),result=kind,cause=cause,
        critical=m.critical,events=list(m.events),trace=list(m.trace_log),strategy=m.advice,changes=list(m.changes),
        conditions=m.v[:22],errors=m.errors)
    if main or kind=='DEATH':
        l.recent=list(m.short)
        path=l.home/('episode-%02d.json'%(s['episodes']%32))
        store(path,obj)
        if main:store(l.home/'latest.json',obj)
    return obj

def replay(home,id):
    path=home/('latest.json' if id is None else 'episode-%02d.json'%(id%32))
    data=json.loads(path.read_text())
    if id is not None and id!=data['episode']:raise ValueError('report rotated')
    print({k:data[k] for k in ('episode','result','cause','turns','minutes','reward','visited')})
    for row in data['trace']:
        print('T',row['turn'],'A',row['action'],'R',row['reward'],'HP',row['gauges'][0])
        for i in range(0,81,9):print(' '.join(row['view'][i:i+9]))
        if sys.stdout.isatty():time.sleep(.12)
