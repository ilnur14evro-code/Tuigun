from pathlib import Path
import subprocess,sys
if 'Карта памяти' not in Path('ai/runtime.py').read_text():
    subprocess.run([sys.executable,'observer.py'],check=True)
changes={}
def edit(name,*pairs):
    p=Path(name)
    s=p.read_text()
    for a,b in pairs:
        if b in s:continue
        if a not in s:raise SystemExit('Версия не совпадает: '+name+' '+a)
        s=s.replace(a,b,1)
    if name.endswith('.py'):compile(s,name,'exec')
    else:subprocess.run(['bash','-n'],input=s,text=True,check=True)
    changes[p]=s
edit('render/field.sh',('training_worker && r>5','training_worker && r>15'),('then r=5','then r=15'))
edit('core/environment.sh',('y=-4;y<=4','y=-15;y<=15'),('x=-4;x<=4','x=-15;x<=15'))
edit('ai/memory.py',('def parse(line):','class View(str): pass\ndef parse(line):'),('    if len(grid)!=81',"""    if len(grid)==961:
        wide=grid
        grid=View(''.join(wide[i*31+11:i*31+20] for i in range(11,20)))
        grid.wide=wide
    if len(grid)!=81"""))
edit('ai/main.py',('self.speed=2','self.speed=0'),('self.gap=[.8,.4,.2,.08,.02]','self.gap=[2.5,1.5,.8,.4,.12]'))
edit('ai/runtime.py',("status={'BUSY':","status={'MISSING':'нет модели или llama-cli','TIMEOUT':'истекло время','INVALID':'ответ отклонён','ERROR':'ошибка','OK':'ответ принят','BUSY':"),("f'Qwen: {status}'","f'Qwen: {status} | принято: {advisor.valid}'"),("f'Попытка: {label(m.action)}'","f'Агент пробует: {label(m.action)}'"),('rx=(w-1)//2',"""scale=2 if w>=61 else 1
            rx=(w-1)//(2*scale)
            wide=getattr(m.grid,'wide','')"""),("if abs(x)<=4 and abs(y)<=4:", """if wide and abs(x)<=15 and abs(y)<=15:
                    c=wide[(y+15)*31+x+15]
                    if c!=' ':return c
                if abs(x)<=4 and abs(y)<=4:"""),("''.join(tile(x,y) for x in range(-rx,rx+1))","(' '*(scale-1)).join(tile(x,y) for x in range(-rx,rx+1)).center(w)"),('Сейчас: 9x9 | вне поля: память','Обзор до 31x31 | ИИ: 9x9 | +/- скорость'),('P pause N step TAB agent +/-','P пауза N шаг TAB агент +/- темп'),('D stats M mem S save R new 0','D статистика M память S сохранить'))
for p,s in changes.items():
    backup=p.with_suffix(p.suffix+'.prewide')
    if not backup.exists():backup.write_bytes(p.read_bytes())
    p.write_text(s)
print('Обзор установлен')
