"""Only the visible protocol is available here, never a world handle."""
import json, math, random
from collections import deque
from pathlib import Path
R=json.loads(Path(__file__).with_name('rewards.json').read_text())
def clamp(x): return max(-1.,min(1.,x))
def tokenize(view):
    # A stable permutation. No registry of item names or properties.
    return tuple(0 if ch==' ' else 1+((ord(ch)-32)*37+11)%95 for ch in view)
def vitality(v):
    return (2*v[0]+v[1]+v[2]+.5*v[3]+.25*v[4]+.2*v[13]+.2*v[15]
            -.2*(v[5]+v[6]+v[7]+v[10]+v[11]+v[12]+abs(v[14]-50))-2*v[9])
def parse(line):
    grid,numbers,end,cause=line.rstrip('\n').split('|')
    v=list(map(int,numbers.split()))
    if len(grid)!=81 or len(v)!=35 or grid[40]!='@' or not grid.isprintable():
        raise ValueError('bad observation')
    return grid,v,end,cause

class Mind:
    def __init__(self,obs,knowledge,rng,limit,style='memory'):
        self.rng=rng
        self.db=knowledge
        self.style=style
        self.limit=limit
        self.short=deque(maxlen=128)
        self.events=deque(maxlen=128)
        self.trace=[0.]*40
        self.turn=self.score=self.loops=self.errors=self.discoveries=0
        self.failed=set()
        self.attempts=deque(maxlen=80)
        self.trace_log=deque(maxlen=4096)
        self.changes=deque(maxlen=64)
        self.cells={}
        self.x=self.y=self.z=self.region=0
        self.visited=set()
        self.objects=set()
        self.goal=None
        self.advice=None
        self.critical=None
        self.debt=0
        self.read(obs)
    def read(self,obs):
        self.grid,self.v,self.end,self.cause=obs
        dx,dy,dz=self.v[31:34]
        if dz==9:
            self.region+=1
            self.x=self.y=self.z=0
        self.x+=dx;self.y+=dy
        if dz!=9:self.z+=dz
        self.pos=(self.region,self.z,self.x,self.y)
        self.fresh=self.pos not in self.visited and dz!=9
        if len(self.visited)<8192:self.visited.add(self.pos)
        else:self.fresh=False
        self.ids=tokenize(self.grid)
        new=set(self.ids)-self.objects-{0}
        self.objects.update(new)
        if new:self.events.append([self.turn,'first',sorted(new)])
        self.novel=bool(new)
        # Sparse relative atlas. Refresh seen cells; a collision is inferred
        # only from a failed local move. No absolute origin or hidden tiles.
        for i,k in enumerate(self.ids):
            if k and i!=40:
                key=(self.region,self.z,self.x+i%9-4,self.y+i//9-4)
                old=self.cells.get(key)
                self.cells[key]=(k,self.turn,bool(old and old[0]==k and old[2]))
        if len(self.cells)>4096 or self.turn%128==0:
            self.cells={k:v for k,v in list(self.cells.items())[-3500:] if self.turn-v[1]<512}
        self.front=[]
        for u,w in [(0,-1),(0,1),(-1,0),(1,0)]:
            p=(self.region,self.z,self.x+u,self.y+w)
            info=self.cells.get(p)
            self.front.append(-1 if info and info[2] else (0 if p in self.visited else 1))
        self.context='%d.%d.%d.%d'%(self.v[1]//33,self.v[2]//33,self.v[34],self.ids[31])
    def encode(self):
        visible=[self.ids[y*9+x]/48-1 for y in range(1,8) for x in range(1,8)]
        body=[clamp(a/50-1) for a in self.v[:30]]
        state=visible+body+[float(self.v[34])]+self.front+[
            min(1,self.loops/32),min(1,len(self.visited)/512),self.v[31]/2,self.v[32]/2]
        return [clamp(i) for i in state]+self.trace
    def choose(self,learner,eps):
        self.state=self.encode()
        q=learner.predict(self.state,self.style=="fresh")
        self.value=q[-1]
        q=q[:-1]
        self.keys=[self.context+'.'+str(i) for i in range(40)]
        if self.style=='memory':
            # Penalize repetition based on the observed effect, with short
            # half-life. This has no knowledge of the meaning of any action.
            for age,(act,stalled) in enumerate(reversed(self.attempts)):
                q[act]-=(.6 if stalled else .11)*(.96**age)
            best=-1
            self.goal=None
            for i,k in enumerate(self.keys):
                yes,no,_,_=self.db.get(k,[0,0,0,0])
                n=yes+no
                # A temporary, revisable goal. Only evidence can raise confidence.
                confidence=(yes+1)/(n+2)
                if n:q[i]+=.45*(confidence-.5)
                if yes and confidence>best and confidence>.55:
                    self.goal=i;best=confidence
            if self.goal is not None:q[self.goal]+=.08
            if self.advice and self.turn<self.advice['until']:
                q[self.advice['action']]+=.12*self.advice['sign']
        self.action=self.rng.randrange(40) if self.rng.random()<eps else max(range(40),key=q.__getitem__)
        return self.action
    def finish(self,obs,training=True):
        a=self.action
        old=self.v
        prev=self.pos
        self.turn+=1
        self.read(obs)
        self.trace=[.75*h+.25*(i==a) for i,h in enumerate(self.trace)]
        if a<4 and self.pos==prev and not old[34]:
            u,w=[(0,-1),(0,1),(-1,0),(1,0)][a]
            p=(self.region,self.z,self.x+u,self.y+w)
            if p in self.cells:self.cells[p]=(*self.cells[p][:2],True)
        change=vitality(self.v)-vitality(old)
        loss=min(R['decline'],max(0,-change/6))
        self.debt+=loss
        gain=min(R['recovery'],max(0,change/6),self.debt*.8)
        self.debt=max(0,self.debt-gain/.8)
        # Count support and contradictions per perceptual context/action.
        # No discovery bonus for waiting, random fluctuations or a single sample.
        key=self.keys[a]
        yes,no,paid,estimate=self.db.get(key,[0,0,0,0])
        delta=sum(self.v[22:30])-sum(old[22:30])
        effect=clamp((change+delta)/4)
        prediction_error=abs(effect-estimate)
        good=effect>.05
        failure=(self.context,a)
        stalled=self.pos==prev and not delta and abs(change)<.01 and self.v[34]==old[34]
        self.attempts.append((a,stalled))
        if effect<0 or stalled:
            if failure in self.failed:self.errors+=1
            if len(self.failed)<4096:self.failed.add(failure)
        self.loops=0 if self.fresh or abs(change)>3 or delta else self.loops+1
        bonus=0
        if self.style=='memory' and training:
            n=yes+no
            if good:yes+=1
            else:no+=1
            estimate+=(effect-estimate)/(n+1)
            if good and delta and not self.v[34] and not paid and yes>=4 and yes>=4*no and prediction_error<.4:
                bonus=R['discovery']+R['certainty']/(1+prediction_error)
                paid=1
                self.discoveries+=1
                self.events.append([self.turn,'confirmed',key])
            if len(self.db)<65536 or key in self.db:
                self.db[key]=[yes,no,paid,estimate]
                self.changes.append([key,yes,no,paid])
        if self.fresh and self.region==0:
            bonus+=R['explore']/math.sqrt(1+len(self.visited)/64)
        if self.loops>=8:bonus+=R['loop']
        if self.advice and a==self.advice['action'] and self.turn<self.advice['until'] and change:
            agrees=change*self.advice['sign']>0
            self.advice['support' if agrees else 'against']+=1
            if self.advice['against']>self.advice['support']+1:self.advice['until']=self.turn
        if min(self.v[:3])<20 or self.v[13]<35:
            if self.critical is None:
                self.critical=self.turn
                self.events.append([self.turn,'critical'])
        if abs(change)>5 or delta or self.end!='RUN':
            self.events.append([self.turn,self.end,a,round(change,1),delta,self.goal])
        if self.end=='RUN' and (self.turn>=self.limit or self.loops>=192):
            self.end='TRUNCATED';self.cause='LIMIT' if self.turn>=self.limit else 'LOOP'
        terminal=self.end in ('DEATH','DEFEAT','SUCCESS')
        reward=R[self.end] if terminal else gain-loss+bonus
        self.score+=reward
        self.short.append(dict(turn=self.turn,action=a,goal=self.goal,view=self.grid,
                               gauges=self.v,reward=round(reward,4),event=self.end))
        self.trace_log.append(self.short[-1])
        return self.state,a,reward,self.encode(),terminal
