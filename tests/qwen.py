"""CLI protocol regression tests. No weights, inference or network required."""
from pathlib import Path
import tempfile, os, sys, subprocess

with tempfile.TemporaryDirectory() as td:
    stub=Path(td)/'test-cli'
    env=dict(os.environ,TUIGUN_CLI=str(stub),TUIGUN_DATA=td)
    def probe(code):
        stub.write_text('#!'+sys.executable+'\nimport sys,os\n'+code)
        stub.chmod(0o700)
        return subprocess.run(['bash','run.sh','check-qwen','--model',str(stub)],
            cwd=Path(__file__).resolve().parents[1],env=env,
            capture_output=True,text=True,timeout=12)

    r=probe("""assert os.path.isdir(os.environ['HOME'])
assert '--offline' in sys.argv and '--json-schema' in sys.argv
if '--reasoning' in sys.argv:
    sys.exit('error: invalid argument: --reasoning')
print('{"action":3,"sign":1,"lesson":"test","hypothesis":"test"}')
""")
    assert r.returncode==0 and 'validated=1' in r.stdout,r
    r=probe(r"sys.exit('error: cannot load model\\x1b[2J')")
    assert r.returncode and 'cannot load model' in r.stderr and '\x1b' not in r.stderr,r
    r=probe("sys.exit('unknown option --bad')")
    assert r.returncode and 'unknown option' in r.stderr,r
    assert not list(Path(td).glob('ddqn.*'))
    print('PASS: CLI argument fallback, isolated HOME, bounded retry, diagnostic output')
