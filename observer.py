from pathlib import Path
p=Path('ai/runtime.py')
src=p.read_text()
if 'Карта памяти' in src: quit()
a=src.index('            height=max(1,min(9,h-7))')
b=src.index('        self.put(lines',a)
new="""            actions='север юг запад восток J X F Z пить есть лечение отдых купить_воду купить_еду продать крыша колодец наполнить почта дом печь питание основать огонь Новая рудник мост сервис ячейка перевязка перезарядка купить_лекарство L точка запятая R создать_инструмент помощь нанять радио'.split()
            def label(i):
                return actions[i] if isinstance(i,int) and 0<=i<len(actions) else str(i)
            status={'BUSY':'обрабатывает запрос','OFF':'отключён','IDLE':'ожидает'}.get(advisor.status,advisor.status)
            lines=[f'Агент {index+1}/{count}  Ход {m.turn}  '+('ПАУЗА' if pause else f'x{speed+1}'),
                   f'Попытка: {label(m.action)}',
                   f'Qwen: {status}',
                   'Совет: '+(('за ' if m.advice['sign']>0 else 'против ')+label(m.advice['action']) if m.advice and m.turn<m.advice['until'] else 'нет активного'),
                   f'Здоровье {v[0]}  Энергия {v[3]}',
                   f'Вода {v[1]}  Еда {v[2]}  Тепло {v[14]}']
            if h<19: lines=lines[1:4]
            ry=max(0,(h-len(lines)-5)//2)
            rx=(w-1)//2
            def tile(x,y):
                if not x and not y:return '@'
                if abs(x)<=4 and abs(y)<=4:
                    c=m.grid[(y+4)*9+x+4]
                    if c!=' ':return c
                old=m.cells.get((m.region,m.z,m.x+x,m.y+y))
                if not old or not old[0]:return ' '
                c=chr(32+((old[0]-12)*18)%95)
                return ':' if c in '.@' else c.lower()
            lines.append('Карта памяти | @ агент | : след обзора')
            for y in range(-ry,ry+1):
                lines.append(''.join(tile(x,y) for x in range(-rx,rx+1)))
            lines.append('Сейчас: 9x9 | вне поля: память')
"""
out=src[:a]+new+src[b:]
compile(out,str(p),'exec')
p.with_suffix('.py.original').write_text(src)
p.write_text(out)
