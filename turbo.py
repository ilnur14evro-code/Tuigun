from pathlib import Path
import shutil,subprocess
root=Path(__file__).resolve().parent
src=root/'ai'
dst=root/'turbo_ai'
if not (src/'main.py').is_file():raise SystemExit('Положи turbo.py рядом с menu.sh')
files={p.name:p.read_text() for p in src.glob('*.py')}
def edit(f,a,b):
 if a not in files[f]:raise SystemExit('Не подходит версия: '+f+' '+a[:40])
 files[f]=files[f].replace(a,b,1)
edit('main.py','from advisor import Advisor','from advisor import Advisor as Classic\nfrom resident import Brain,enabled\nAdvisor=Brain if enabled else Classic')
edit('main.py',"        if k=='0':self.stop=True","""        if k in ('q','f','l') and self.screen:
            name={'q':'monitor','f':'full','l':'legend'}[k]
            setattr(self.screen,name,not getattr(self.screen,name,False))
            self.screen.prev=[]
        elif k=='0':self.stop=True""")
edit('runtime.py','        w,h=shutil.get_terminal_size()\n        w=min(w,120);h=min(h,48)\n        s=l.stats',"""        from resident import draw
        if not self.panel and draw(self,m,advisor,index,count,pause,speed):return
        w,h=shutil.get_terminal_size()
        w=min(w,120);h=min(h,48)
        s=l.stats""")
import re
files['memory.py'],n=re.subn(r"q\[self.advice\['action'\]\]\+=.*?\*self.advice\['sign'\]", """q[self.advice['action']]+=float(__import__('os').getenv('TG_WEIGHT','0.12'))*self.advice['sign']""",files['memory.py'])
if n!=1:raise SystemExit('Не найден вес')
files['resident.py']=r'''import os,time,json,subprocess,socket,secrets,statistics,shutil,sys
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from urllib.request import Request,build_opener,ProxyHandler
from collections import deque
enabled=os.getenv('TG_ENGINE','1')=='1'
base=Path.home()/'.tuigun-ai'
names=['север','юг','запад','восток']+['#'+str(i) for i in range(4,40)]
names[10:14]=['пить','есть','лечиться','отдых']
goals=['разведка','вода','еда','лечение','отдых']
class Server:
 def __init__(self,model,t):
    self.p=None
    with socket.socket() as s:
        s.bind(('127.0.0.1',0));port=s.getsockname()[1]
    self.url='http://127.0.0.1:'+str(port)
    self.key=secrets.token_hex(20)
    self.http=build_opener(ProxyHandler({}))
    with open(base/'server.log','a') as log:
        self.p=subprocess.Popen(['llama-server','-m',str(model),'--host','127.0.0.1','--port',str(port),'--api-key',self.key,'-t',str(t),'-c','1024','-np','1','-ngl','0'],stdout=log,stderr=log,stdin=subprocess.DEVNULL)
 def call(self,path,data=None):
    req=Request(self.url+path,None if data is None else json.dumps(data).encode(),{'Authorization':'Bearer '+self.key,'Content-Type':'application/json'})
    with self.http.open(req,timeout=12) as r:return json.load(r)
 def ready(self):
    for _ in range(150):
        if self.p.poll()!=None:raise RuntimeError('См. ~/.tuigun-ai/server.log')
        try:self.call('/health');break
        except Exception:time.sleep(.2)
    else:raise TimeoutError('Запуск')
    for c in 'ABCDE':
        if len(self.call('/tokenize',dict(content=c,add_special=False))['tokens'])!=1:raise ValueError('Токенизация '+c)
 def ask(self,d):
    prompt='Survival. Choose one priority. A explore if stable B water if thirsty C food if hungry D heal if injured E rest if tired. Lower values are worse. HP water food energy warmth last4_action_ids: '+d+'\nChoice:'
    x=self.call('/completion',dict(prompt=prompt,grammar='root ::= [ABCDE]',cache_prompt=True,n_predict=1,temperature=0,stream=False))
    return list('ABCDE').index(x['content'])
 def close(self):
    if self.p and self.p.poll()==None:
        self.p.terminate()
        try:self.p.wait(3)
        except subprocess.TimeoutExpired:self.p.kill();self.p.wait()
class Brain:
 def __init__(self,args):
    self.model=Path(args.model).expanduser()
    self.binary=shutil.which('llama-server')
    self.status='OFF' if args.llm!='qwen' else ('IDLE' if self.binary and self.model.is_file() else 'MISSING')
    self.pool=ThreadPoolExecutor(1);self.server=self.job=None
    self.period=args.interval;self.last=-999;self.valid=self.stale=self.latency=0
    self.detail='';self.times=deque(maxlen=50);self.owner=None;self.goal=0;self.data=''
    self.threads=int(os.getenv('TG_THREADS','4'))
 def request(self,m,step):
    if self.status not in ('IDLE','OK','BUSY') or m.end!='RUN':return
    self.active=m
    if self.job:return
    v=tuple(m.v[i] for i in (0,1,2,3,14))
    if m is self.owner and m.turn-self.last < (max(2,self.period//2) if min(v[:4])<30 else self.period):return
    self.owner=m;self.last=m.turn;self.snapshot=v
    self.data=' '.join(map(str,v))+' '+','.join(str(x['action']) for x in list(m.short)[-4:])
    self.started=time.monotonic();self.status='BUSY'
    try:
        if not self.server:
            self.server=Server(self.model,self.threads)
            def first():self.server.ready();return self.server.ask(self.data)
            self.job=self.pool.submit(first)
        else:self.job=self.pool.submit(self.server.ask,self.data)
    except Exception as e:self.status='ERROR';self.detail=str(e)
 def poll(self,history):
    if not self.job or not self.job.done():return
    job,self.job=self.job,None
    try:g=job.result()
    except Exception as e:self.status='ERROR';self.detail=str(e);return
    self.latency=round(time.monotonic()-self.started,3)
    if self.valid:self.times.append(self.latency)
    self.valid+=1;self.status='OK';m=self.owner
    if m is not self.active or m.end!='RUN' or m.turn-self.last>24 or max(abs(m.v[i]-self.snapshot[i]) for i in range(4))>15:
        self.stale+=1;return
    self.goal=g;m.priority=g
    m.advice=dict(action=[0,10,11,12,13][g],sign=1,at=m.turn,until=m.turn+min(24,max(6,self.period*2)),support=0,against=0,lesson=goals[g],context=m.context,result=m.end,hypothesis='priority')
 def close(self):
    if self.server:self.server.close()
    self.pool.shutdown(wait=True)
def route(m):
    a=m.advice
    if not a or a.get('hypothesis')!='priority' or m.turn>=a['until']:return
    if m.priority and m.v[[0,1,2,0,3][m.priority]]>=85:a['until']=m.turn;return
    if m.priority and a['against']<=a['support']:return
    def age(i):
        dx,dy=[(0,-1),(0,1),(-1,0),(1,0)][i]
        x=m.cells.get((m.region,m.z,m.x+dx,m.y+dy))
        return (bool(x and x[2]),x[1] if x else -1,(i+m.turn//5)%4)
    a['action']=min(range(4),key=age)
def draw(s,m,b,i,n,pause,speed):
    if os.getenv('TG_HUD','1')!='1':return False
    w,h=shutil.get_terminal_size();w=min(118,w-1)
    if h<17 or w<32:return False
    v=m.v;full=getattr(s,'full',False)
    title=f'Агент {i+1}/{n}  ход {m.turn}  '+('ПАУЗА' if pause else 'темп '+str(speed))
    rows=[title];a=m.advice
    live=a and m.turn<a['until']
    goal=a['lesson'] if live else 'нет активной'
    if not full:
        def bar(k):
            x=max(0,min(100,v[k]));return '█'*(x//10)+'░'*(10-x//10)+f'{x:4}'
        if w<62:rows+=[f'Здоровье {v[0]}  Энергия {v[3]}',f'Вода {v[1]}  Еда {v[2]}  Тепло {v[14]}',f'Qwen {b.status} | {goal}']
        else:rows+=['Здоровье '+bar(0)+'   Энергия '+bar(3), 'Вода     '+bar(1)+'   Еда     '+bar(2)+'  Тепло '+str(v[14]),f'Qwen {b.status}  {b.latency} с | Цель: '+goal]
        if not hasattr(m,'journal'):m.journal=deque(maxlen=3);m.mark=0
        if time.monotonic()>m.mark:
            m.mark=time.monotonic()+2
            m.journal.append(f'{m.turn}: '+ ' › '.join(names[x['action']] for x in list(m.short)[-4:]))
        rows+=list(m.journal)
    if getattr(s,'monitor',False):
        rows+=['QWEN | локальный советник',str(b.detail)[:w],f'Ответы {b.valid} | устарело {getattr(b,"stale",0)}',f'Смен выбора {getattr(m,"flips",0)} из {getattr(m,"checks",0)}']
        if isinstance(b,Brain):
            rows+=[f'CPU {b.threads} | интервал {b.period}', 'Среднее без старта: '+(str(round(statistics.mean(b.times),3)) if b.times else '...'),'HP вода еда энергия тепло | ID ходов',b.data,'Последняя принятая цель: '+(goals[b.goal] if b.valid>b.stale else 'нет'),'Запрос агента на ходу '+str(b.last)]
        if live:rows+=['Совет: '+names[a['action']],f"За {a['support']} против {a['against']}"]
    if getattr(s,'legend',False):rows+=['@ агент | : путь | тусклое = память','Яркое = обзор 9×9 | # и прочие: символы мира']
    foot=['Q Qwen  F карта  L легенда  D стат.','P пауза  TAB агент  +/- темп  S запись  0 выход']
    rows=rows[:h-3];height=h-len(rows)-2
    if not hasattr(m,'atlas'):m.atlas={};m.path=deque(maxlen=22)
    if not m.path or m.path[-1]!=m.pos:m.path.append(m.pos)
    for j,c in enumerate(m.grid):
        if c not in ' @':m.atlas[m.region,m.z,m.x+j%9-4,m.y+j//9-4]=c
    if len(m.atlas)>5000:m.atlas={k:c for k,c in m.atlas.items() if k in m.cells}
    path=set(m.path);width=w//2
    for y in range(height):
        line='';dy=y-height//2;lastshade=None
        for x in range(width):
            dx=x-width//2;k=(m.region,m.z,m.x+dx,m.y+dy)
            c=m.grid[(dy+4)*9+dx+4] if max(abs(dx),abs(dy))<=4 else ' '
            shade=250 if c=='.' else 255
            if c==' ':c=m.atlas.get(k,' ');shade=240
            if k in path and c in ' .':c=':';shade=247
            line+=('\033[7m@\033[0m ' if c=='@' else '  ' if c==' ' else ('' if shade==lastshade else f'\033[38;5;{shade}m')+c+' ')
            if c!=' ':lastshade=None if c=='@' else shade
        rows.append(line.rstrip()+'\033[0m')
    out=[x[:w].ljust(w) if '\033' not in x else x for x in rows+foot]
    old=getattr(s,'turbo_rows',[]) if getattr(s,'turbo_size',None)==(w,h) else []
    s.turbo_size=(w,h)
    print(''.join(f'\033[{j+1};1H'+x+'\033[K' for j,x in enumerate(out) if not s.prev or j>=len(old) or old[j]!=x),end='',flush=True)
    s.turbo_rows=out;s.prev=['']*h;s.size=(-1,-1)
    return True
if __name__=='__main__':
    scores=[]
    for t in (2,4,6):
        srv=Server(base/'qwen.gguf',t)
        try:
            srv.ready();srv.ask('90 60 60 50 50 1,2,3,0');vals=[]
            for j in range(7):
                start=time.monotonic();srv.ask(f'90 {20+j*8} 60 50 50 1,2,3,0');vals.append(time.monotonic()-start)
            scores.append((statistics.median(vals),t));print(t,'потоков, медиана с:',round(scores[-1][0],3))
        finally:srv.close()
    (base/'threads').write_text(str(min(scores)[1]))
'''
edit('memory.py',"        if self.advice and self.turn<","        from resident import route\n        route(self)\n        if self.advice and self.turn<") if False else None
files['memory.py']=re.sub(r'(?m)^( +)(if self.advice and self.turn<)',r'\1from resident import route\n\1route(self)\n\1\2',files['memory.py'],count=1)
run=(root/'run.sh').read_text()
if 'ai/main.py' not in run:raise SystemExit('Не найден запуск ai/main.py')
run=run.replace('ai/main.py','turbo_ai/main.py')
menu="""#!/usr/bin/env bash
cd "$(dirname "$0")" || exit
cfg="$HOME/.tuigun-ai"
mkdir -p "$cfg"
n=2; p=8; export TG_ENGINE=1 TG_HUD=1 TG_WEIGHT=0.30
if [[ -f $cfg/turbo.conf ]]; then read -r n p TG_ENGINE TG_HUD TG_WEIGHT < "$cfg/turbo.conf"; fi
while :; do
 TG_THREADS=$(cat "$cfg/threads" 2>/dev/null || echo 4); export TG_THREADS
 echo "$n $p $TG_ENGINE $TG_HUD $TG_WEIGHT" > "$cfg/turbo.conf"
 stty sane 2>/dev/null || true
 clear
 printf 'TUIGUN | CPU %s | фон %s | интервал %s\n1 Играть\n2 Наблюдать без Qwen\n3 Наблюдать с Qwen\n4 Фон без Qwen\n5 Фон с Qwen\n6 Настройки Qwen\n7 Число фоновых агентов\n8 Новый HUD: %s\n9 Калибровка CPU\n10 Все прежние режимы и обучение\n11 Лог сервера\n0 Выход\n' "$TG_THREADS" "$n" "$p" "$TG_HUD"
 read -r k || break
 case $k in
 0) break;;
 1) bash run.sh play;;
 2) bash turbo-run.sh watch --no-llm;;
 3) bash turbo-run.sh watch --llm qwen --interval "$p";;
 4) bash turbo-run.sh hybrid --agents "$n" --no-llm;;
 5) bash turbo-run.sh hybrid --agents "$n" --llm qwen --interval "$p";;
 6) echo "1 Сервер стратег (1) / CLI (0): $TG_ENGINE
2 Вес $TG_WEIGHT
3 Интервал $p";read -r a
 case $a in
 1) TG_ENGINE=$((1-TG_ENGINE));;
 2) read -rp '0.12 / 0.30 / 0.50: ' v; [[ $v =~ ^0\.(12|30|50)$ ]] && TG_WEIGHT=$v;;
 3) read -rp '1-99: ' v; [[ $v =~ ^[1-9][0-9]?$ ]] && p=$v;;esac; continue;;
 7) read -rp '1/2/3/4/8: ' v; [[ $v =~ ^[12348]$ ]] && n=$v;continue;;
 8) TG_HUD=$((1-TG_HUD));continue;;
 9) python turbo_ai/resident.py;;
 10) bash menu.sh;continue;;
 11) tail -25 "$cfg/server.log";;
 *) continue;;
 esac
 read -rp 'Enter: меню ' a
done
"""
edit('main.py','if self.screen and i==self.selected:self.paint()', 'if self.screen and i==self.selected:self.dirty=True')
edit('main.py','self.refresh=now+1','self.refresh=now+1/24')
edit('main.py','                    self.paint()\n                for i,entry','                    if getattr(self,"dirty",True) or now>=getattr(self,"heartbeat",0):\n                        self.paint();self.dirty=False;self.heartbeat=now+.25\n                if self.screen:wait=min(wait,max(0,self.refresh-now))\n                for i,entry')
for f,s in files.items():compile(s,f,'exec')
for s in (run,menu):subprocess.run(['bash','-n'],input=s,text=True,check=True)
dst.mkdir(exist_ok=True)
# Share all runtime assets with the native build; never duplicate binaries.
import ctypes
for name in ('native.so','rewards.json'):
    if not (src/name).is_file():raise SystemExit(f'Отсутствует {src/name}: сначала выполните bash install.sh')
ctypes.CDLL(str(src/'native.so'))
for asset in src.iterdir():
    if asset.suffix in ('.py','.pyc') or asset.name.startswith('.') or not asset.is_file():continue
    target=dst/asset.name
    tmp=dst/('.link-'+asset.name)
    tmp.unlink(missing_ok=True)
    tmp.symlink_to(Path('..')/'ai'/asset.name)
    tmp.replace(target)
for name in ('native.so','rewards.json'):
    assert (dst/name).samefile(src/name)
ctypes.CDLL(str(dst/'native.so'))
for f,s in files.items():(dst/f).write_text(s)
(root/'turbo-run.sh').write_text(run)
(root/'turbo.sh').write_text(menu)
print('bash turbo.sh')
