import os,sys,random,tempfile,hashlib,subprocess
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'ai'))
from policy import Learner,HERE
from memory import Mind,parse
from runtime import World
from advisor import summary,validate,parse_reply
def rejected(fn):
    try:fn()
    except (ValueError,ArithmeticError):return
    raise AssertionError('accepted invalid input')

def main():
    with tempfile.TemporaryDirectory() as td:
        home=Path(td)
        l=Learner(home)
        w=World(33,'endless')
        try:
            obs=w.read()
            m=Mind(obs,l.knowledge,random.Random(44),48)
            assert m.pos==(0,0,0,0) and len(obs[0])==81
            assert not ({'seed','px','py','map','cells','cause'}&set(summary(m)))
            assert isinstance(summary(m)['objects'][0],int)
            for i in range(48):
                w.send(m.choose(l,.8))
                l.remember(*m.finish(w.read()))
        finally:w.close()
        assert m.end=='TRUNCATED' and len(m.short)==48
        assert Mind(obs,{},random.Random(3),1).pos==(0,0,0,0)
        x=m.encode()
        pristine=l.predict(x)
        for i in range(16):l.update(8)
        assert l.predict(x)!=pristine and l.predict(x,True)==pristine
        l.save()
        l.update(8);expected=l.model()
        l.load(True);l.update(8)
        assert l.model()==expected and len(l.replay)==48
        l.save()
        (home/'ddqn.0').write_bytes(b'broken')
        l.load(True)
        assert l.stats['updates']==16
        rejected(lambda:l.predict([float('nan')]*128))
        rejected(lambda:parse('invalid'))
        for data in ['{"action":"touch X"}','{"a":1,"a":2}',
                     '{"action":true,"sign":1,"hypothesis":"a","lesson":"b"}']:
            rejected(lambda:validate(data))
        validate('{"action":2,"sign":-1,"hypothesis":"a","lesson":"b"}')
        reply='{"action":2,\n"sign":-1,"hypothesis":"a","lesson":"b"}'
        assert parse_reply('banner\n'+reply+'\nfooter')['action']==2
        rejected(lambda:parse_reply(reply+'\n'+reply))
        rejected(lambda:parse_reply(reply+'bad'))
        env=dict(os.environ,TUIGUN_DATA=td,HOME=td)
        def run(*cmd):
            return subprocess.run(['bash','run.sh',*cmd],cwd=HERE.parent,env=env,
                check=True,capture_output=True,timeout=90).stdout
        out=run('train','--agents','2','--steps','48','--limit','12','--llm','qwen','--model',td+'/none')
        assert b'MISSING' in out and b'steps 48' in out
        before=[f.read_bytes() for f in sorted(home.glob('ddqn.*'))]
        result=run('evaluate','--seeds','1','--limit','4')
        assert b'"memory"' in result and b'qwen SKIP' in result
        assert before==[f.read_bytes() for f in sorted(home.glob('ddqn.*'))]
        assert b'TRUNCATED' in run('replay')
        assert not list(home.glob('.tuigun-*.world.*'))
        print('PASS: native update, exact Adam restart, fallback, strict JSON, headless workers, frozen evaluation, replay')
if __name__=='__main__':main()
