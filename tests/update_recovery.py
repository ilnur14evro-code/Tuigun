"""update.sh must survive being killed between the two renames of the swap.

curl is replaced by a shim that serves files from this checkout, and mv by a
shim that sends SIGKILL to the updater exactly between "old -> rollback" and
"new -> target". SIGKILL cannot be trapped, so only the next run can repair it.
Not part of install.sh (an update runs install.sh, which would recurse).
"""
import os, shutil, signal, subprocess, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
URL = 'https://raw.githubusercontent.com/ilnur14evro-code/Tuigun/main/'

CURL = r'''#!/usr/bin/env bash
out=; url=
while (($#)); do
    case $1 in
        -o) out=$2; shift 2 ;;
        --retry) shift 2 ;;
        -*) shift ;;
        *) url=$1; shift ;;
    esac
done
[[ ${FAKE_CURL_FAIL:-} ]] && exit 22
rel=${url#%s}
[[ -f $FAKE_SRC/$rel ]] || exit 22
cp -- "$FAKE_SRC/$rel" "$out"
'''

KILL_MV = r'''#!/usr/bin/env bash
for last; do :; done
if [[ $last == "$HOME/Tuigun-current" && " $* " == *".Tuigun.stage."* ]]; then
    kill -KILL "$PPID"; sleep 2; exit 1
fi
exec /bin/mv "$@"
'''


def fail(msg):
    print('FAIL', msg, file=sys.stderr)
    sys.exit(1)


def check(cond, msg):
    if not cond:
        fail(msg)


class Case:
    def __init__(self, tmp, name):
        self.home = Path(tmp) / name / 'home'
        self.shims = Path(tmp) / name / 'shims'
        self.home.mkdir(parents=True)
        self.shims.mkdir()
        self.target = self.home / 'Tuigun-current'
        self.backup = self.home / '.Tuigun.rollback'
        self.shim('curl', CURL % URL)

    def shim(self, name, text):
        p = self.shims / name
        p.write_text(text)
        p.chmod(0o755)

    def old_install(self):
        self.target.mkdir()
        (self.target / 'old.txt').write_text('old')

    def run(self, **extra):
        env = dict(os.environ, HOME=str(self.home), FAKE_SRC=str(ROOT),
                   PATH=f'{self.shims}:{os.environ["PATH"]}', **extra)
        env.pop('TUIGUN_DATA', None)
        return subprocess.run(['bash', str(ROOT / 'update.sh')], env=env,
                              stdin=subprocess.DEVNULL, capture_output=True,
                              text=True, timeout=240)

    def leftovers(self):
        return sorted(p.name for p in self.home.glob('.Tuigun.*')
                      if not p.name.endswith('.lock'))


def new_game_installed(case):
    return (case.target / 'run.sh').is_file() and not (case.target / 'old.txt').exists()


with tempfile.TemporaryDirectory() as tmp:
    # 1. Plain update replaces the old install and leaves nothing behind.
    c = Case(tmp, 'plain')
    c.old_install()
    r = c.run()
    check(r.returncode == 0, 'plain update failed: ' + r.stderr[-400:])
    check(new_game_installed(c) and (c.target / 'ai' / 'native.so').is_file(), 'plain: not installed')
    check(not c.leftovers(), f'plain: leftovers {c.leftovers()}')
    print('PASS: plain update leaves exactly one installation')

    # 2. SIGKILL between the renames, then the next run repairs and updates.
    c = Case(tmp, 'killed')
    c.old_install()
    c.shim('mv', KILL_MV)
    r = c.run()
    check(r.returncode == -signal.SIGKILL, f'updater was not killed (rc={r.returncode})')
    check(not c.target.exists() and (c.backup / 'old.txt').is_file(),
          'kill window not reached: expected missing target and a fixed-path rollback')
    (c.shims / 'mv').unlink()
    r = c.run()
    check(r.returncode == 0, 'rerun after kill failed: ' + r.stderr[-400:])
    check(new_game_installed(c), 'rerun after kill: not installed')
    check(not c.leftovers(), f'rerun after kill: leftovers {c.leftovers()}')
    print('PASS: SIGKILL mid-swap is repaired by the next run')

    # 3. After a kill, even a run that cannot download must give the old game back.
    c = Case(tmp, 'offline')
    c.old_install()
    c.shim('mv', KILL_MV)
    c.run()
    (c.shims / 'mv').unlink()
    r = c.run(FAKE_CURL_FAIL='1')
    check(r.returncode != 0, 'offline run should fail')
    check((c.target / 'old.txt').read_text() == 'old', 'offline: previous version not restored')
    check(not c.backup.exists(), 'offline: rollback not consumed')
    print('PASS: previous version restored even when the new download fails')

    # 4. Killed after the second rename: new game active, stale rollback removed.
    c = Case(tmp, 'finish')
    c.target.mkdir()
    (c.target / 'run.sh').write_text('new')
    c.backup.mkdir()
    (c.backup / 'old.txt').write_text('old')
    r = c.run(FAKE_CURL_FAIL='1')
    check(r.returncode != 0 and not c.backup.exists() and (c.target / 'run.sh').is_file(),
          'finish: stale rollback not cleaned')
    print('PASS: finished swap with stale rollback is cleaned up')

    # 5. Rollback left by older versions (name with PID) is recovered too.
    c = Case(tmp, 'legacy')
    legacy = c.home / '.Tuigun.rollback.4242'
    legacy.mkdir()
    (legacy / 'old.txt').write_text('old')
    r = c.run(FAKE_CURL_FAIL='1')
    check((c.target / 'old.txt').read_text() == 'old', 'legacy rollback not restored')
    print('PASS: rollback from older update.sh is recovered')
