from pathlib import Path
out={}
def patch(name,a,b):
 p=Path('ai/'+name+'.py')
 s=out.get(p,p.read_text())
 if b in s:return
 if a not in s:raise SystemExit('Несовместимая версия: '+name)
 out[p]=s.replace(a,b,1)
patch('main','            self.advisor.request(m,self.count)','            if not self.screen or i==self.selected:\n                self.advisor.request(m,self.count)')
patch('advisor','deque(maxlen=3)','deque(maxlen=1)')
patch('advisor',"'-t','2','-c'","'-t','4','-c'")
patch('memory','        if self.advice and self.turn<', '        if self.advice and self.turn<') 
patch('memory',"                q[self.advice['action']]+=.12*self.advice['sign']", """                self.before_hint=max(range(40),key=q.__getitem__)
                q[self.advice['action']]+=.12*self.advice['sign']""")
patch('memory','        self.action=self.rng.randrange(40) if self.rng.random()<eps else max(range(40),key=q.__getitem__)',"""        explore=self.rng.random()<eps
        self.action=self.rng.randrange(40) if explore else max(range(40),key=q.__getitem__)
        before=getattr(self,'before_hint',None)
        self.before_hint=None
        if before is not None and not explore:
            self.checks=getattr(self,'checks',0)+1
            if before!=self.action:
                self.flips=getattr(self,'flips',0)+1
                self.last_flip=(before,self.action)""")
patch('runtime','            if h<19:',"""            pair=getattr(m,'last_flip',None)
            if h>=23:
                lines+= [f"Qwen: прошлый ответ {advisor.latency} с | смен выбора: {getattr(m,'flips',0)} из {getattr(m,'checks',0)}",
                         ('Последняя смена: '+label(pair[0])+' -> '+label(pair[1])) if pair else 'Пока не меняла выбор этого агента']
            if h<19:""")
for p,s in out.items():compile(s,str(p),'exec')
for p,s in out.items():
 b=p.with_suffix('.py.prefocus')
 if not b.exists():b.write_bytes(p.read_bytes())
 p.write_text(s)
