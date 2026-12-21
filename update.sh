#!/usr/bin/env bash
# Verified, in-place update. Exactly one installed game remains.
# During the swap the previous game waits at the fixed path ~/.Tuigun.rollback.
# If the updater is killed (SIGKILL, Android, power loss) the next run repairs it.
set -euo pipefail
umask 077
ref=${1:-main}
[[ $ref == main || $ref =~ ^[0-9a-f]{40}$ ]] || { echo 'Use main or a full commit SHA' >&2; exit 2; }
base=https://raw.githubusercontent.com/ilnur14evro-code/Tuigun/$ref
target=$HOME/Tuigun-current
backup=$HOME/.Tuigun.rollback
exists() { [[ -e $1 || -L $1 ]]; }
locked=0
if command -v flock >/dev/null; then
    exec 9>"$HOME/.Tuigun.lock"
    flock -n 9 || { echo 'Another Tuigun update is running' >&2; exit 1; }
    locked=1
fi
drop_backup() {
    local old
    if [[ -L $1 ]]; then
        old=$(readlink -f -- "$1" || :)
        rm -f -- "$1"
        case "$old" in "$HOME"/Tuigun.build.*) rm -rf -- "$old" ;; esac
    elif [[ -e $1 ]]; then
        rm -rf -- "$1"
    fi
}
recover() {
    local legacy stale
    if ! exists "$target" && ! exists "$backup"; then
        for legacy in "$HOME"/.Tuigun.rollback.[0-9]*; do   # older update.sh used a PID suffix
            if exists "$legacy"; then mv -T -- "$legacy" "$backup"; break; fi
        done
    fi
    if exists "$backup"; then
        # The swap is: target -> backup, then stage -> target. Both present means the
        # second step finished, so the verified new game is active and backup is stale.
        if exists "$target"; then
            echo 'Finishing an interrupted update' >&2
            drop_backup "$backup"
        else
            echo 'Restoring the previous game after an interrupted update' >&2
            mv -T -- "$backup" "$target"
        fi
    fi
    if ((locked)); then
        for stale in "$HOME"/.Tuigun.stage.*; do [[ -d $stale ]] && rm -rf -- "$stale"; done
    fi
    return 0
}
recover
! exists "$backup" || { echo 'Rollback path occupied' >&2; exit 1; }
stage=$(mktemp -d "$HOME/.Tuigun.stage.XXXXXXXX")
cleanup() {
    local rc=$?
    trap - EXIT
    if ((rc)) && ! exists "$target" && exists "$backup"; then
        mv -T -- "$backup" "$target" || echo 'Restore the previous game: mv ~/.Tuigun.rollback ~/Tuigun-current' >&2
    fi
    [[ -d $stage ]] && rm -rf -- "$stage"
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
cd "$stage"
curl -fsSL --retry 2 "$base/SHA256SUMS" -o SHA256SUMS
while read -r digest file; do
    [[ $digest =~ ^[a-f0-9]{64}$ &&
       $file =~ ^((core|world|render|tests|systems|ai)/)?[a-zA-Z0-9_-]+[.][a-zA-Z0-9_-]+$ ]] ||
         { echo "Invalid manifest entry: $file" >&2; exit 1; }
    mkdir -p -- "$(dirname -- "$file")"
    curl -fsSL --retry 2 "$base/$file" -o "$file"
done < SHA256SUMS
sha256sum -c SHA256SUMS
# Fully compile and test the new version before replacing the old installation.
bash install.sh --no-llm < /dev/null
sync || :
if exists "$target"; then mv -T -- "$target" "$backup"; fi
mv -T -- "$stage" "$target" || { echo 'Could not activate candidate; restoring previous installation' >&2; exit 1; }
sync || :
drop_backup "$backup"
echo 'Tuigun updated in place. Start: bash ~/Tuigun-current/run.sh'
