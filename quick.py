from pathlib import Path
out={}
def change(file,a,b):
 p=Path(file)
 s=out.get(p,p.read_text())
 if b in s:return
 if a not in s:raise SystemExit('Нужна версия с focus.py: '+file+' '+a[:30])
 out[p]=s.replace(a,b,1)
change('ai/advisor.py','        self.period=args.interval',"""        self.fast=os.getenv('TUIGUN_FAST')=='1'
        self.period=args.interval""")
change('ai/advisor.py','        self.queue.append((m,summary(m)))',"""        if self.fast:
            if self.job or m.end!='RUN':return
            data=dict(turn=m.turn,hp=m.v[0],water=m.v[1],food=m.v[2],energy=m.v[3],warmth=m.v[14],
                      last=[x['action'] for x in list(m.short)[-4:]])
            self.queue.append((m,data))
        else:self.queue.append((m,summary(m)))""")
change('ai/advisor.py','        self.output=tempfile.TemporaryFile()',"""        if self.fast:
            prompt='Survival game. Low water:10 drink, low food:11 eat, low hp:12 heal, low energy:13 rest, otherwise 0 north 1 south 2 west 3 east. Avoid repeating failed moves. Return only {"action":integer}. /no_think '+json.dumps(self.data)
            schema=dict(type='object',properties={'action':{'type':'integer','enum':[0,1,2,3,10,11,12,13]}},required=['action'],additionalProperties=False)
            cmd[cmd.index('--json-schema')+1]=json.dumps(schema)
            cmd[cmd.index('-n')+1]='24'
            cmd[-1]=prompt
        self.output=tempfile.TemporaryFile()""")
change('ai/advisor.py',"                idea=parse_reply(raw.decode('utf8','strict'))", """                if self.fast:
                    import re
                    hits=re.findall(r'[{]\\s*"action"\\s*:\\s*(\\d+)\\s*[}]',raw.decode('utf8','strict'))
                    if len(hits)!=1 or int(hits[0]) not in (0,1,2,3,10,11,12,13):raise ValueError('action')
                    idea=dict(action=int(hits[0]),sign=1,hypothesis='Quick action',lesson='Unverified')
                else:idea=parse_reply(raw.decode('utf8','strict'))""")
change('ai/advisor.py','                history.append(idea)','                if not self.fast:history.append(idea)')
change('ai/memory.py',"q[self.advice['action']]+=.12*self.advice['sign']", """q[self.advice['action']]+=(.30 if __import__('os').getenv('TUIGUN_STRONG')=='1' else .12)*self.advice['sign']""")
change('ai/runtime.py','            if h<19:',"""            if h>= thirty and getattr(advisor,'fast',False) and advisor.status!='OFF':
                d=getattr(advisor,'data',{})
                if 'turn' in d:
                    lines.append(f"Запрос #{d['turn']} | здоровье {d['hp']} вода {d['water']} еда {d['food']} энергия {d['energy']} тепло {d['warmth']}")
                    lines.append('До запроса: '+' > '.join(label(a) for a in d['last']))
                lines.append('Недавние ходы: '+' > '.join(label(x['action']) for x in list(m.short)[-4:]))
            if h<19:""".replace('>= thirty','>=30'))
change('menu.sh','period=8',"""period=8
export TUIGUN_FAST=0 TUIGUN_STRONG=0""")
change('menu.sh','14  Сброс обучения',"""14  Сброс обучения
15  Быстрый Qwen: $TUIGUN_FAST (1 вкл)
16  Усилить совет: $TUIGUN_STRONG (1 вкл)""")
change('menu.sh',' 14) read',""" 15) TUIGUN_FAST=$((1-TUIGUN_FAST)); continue;;
 16) TUIGUN_STRONG=$((1-TUIGUN_STRONG)); continue;;
 14) read""")
import subprocess
for p,s in out.items():
 if p.suffix=='.py':compile(s,str(p),'exec')
 else:subprocess.run(['bash','-n'],input=s,text=True,check=True)
for p,s in out.items():
 b=Path(str(p)+'.prequick')
 if not b.exists():b.write_bytes(p.read_bytes())
 p.write_text(s)
print('Готово: пункты 15 и 16')
