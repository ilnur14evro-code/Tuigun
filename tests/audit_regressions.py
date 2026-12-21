"""Post-audit regressions. Offline: uses temporary HOME and no model download."""
import os
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def shell(src, env, timeout=30):
    return subprocess.run(['bash','-c',src], cwd=ROOT, env=env,
                          capture_output=True, text=True, timeout=timeout)

def check_cache(env):
    # The original ration timestamp survives depositing and a full save/reload.
    before=shell("""
source ./game.sh
campaign_start || exit 10
cache_kind=1
receive 1 || exit 11
freshness[selected]=480
minutes=6000
cache_action x
[[ ${#cache_stored[@]} -ge 1 ]] || exit 12
save_world || exit 13
""",env)
    assert before.returncode==0,(before.stdout,before.stderr)
    after=shell("""
source ./game.sh
campaign_start || exit 20
cache_kind=1
minutes=6000
cache_action f
[[ ${freshness[selected]} == 480 ]] || exit 21
""",env)
    assert after.returncode==0,(after.stdout,after.stderr)

def check_campaign_lock(env):
    holder=subprocess.Popen(
        ['bash','-c','source ./game.sh; campaign_start || exit 30; echo LOCK_READY; sleep 3'],
        cwd=ROOT,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
    try:
        assert holder.stdout.readline().strip()=='LOCK_READY',holder.stderr.read()
        duplicate=shell('source ./game.sh; campaign_start',env)
        assert duplicate.returncode!=0,(duplicate.stdout,duplicate.stderr)
        assert 'already uses' in duplicate.stderr,duplicate.stderr
    finally:
        holder.terminate()
        holder.communicate(timeout=6)

def check_no_rest_only_victory(env):
    p=subprocess.Popen(['bash','core/environment.sh','day'],cwd=ROOT,env=env,
                       stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE,text=True,bufsize=1)
    try:
        first=p.stdout.readline()
        assert len(first.split('|'))==4,first
        last=None
        for _ in range(24):
            p.stdin.write('11\n')  # REST: 4 in-game hours
            p.stdin.flush()
            last=p.stdout.readline().rstrip('\n').split('|')
            assert len(last)==4,last
            if last[2]!='RUN':
                break
        assert last[2]!='SUCCESS',last
    finally:
        p.terminate()
        p.communicate(timeout=6)

with tempfile.TemporaryDirectory() as td:
    env=dict(os.environ,HOME=td,WORLD_SEED='83838',TUIGUN_DATA=td)
    check_cache(env)
    check_campaign_lock(env)
    check_no_rest_only_victory(env)
print('PASS: cache freshness across reload, exclusive manual save, no rest-only day victory')
