#!/usr/bin/env bash
# Verified, in-place update. Exactly one installed game remains.
set -euo pipefail
umask 077
ref=${1:-main}
[[ $ref == main || $ref =~ ^[0-9a-f]{40}$ ]] || { echo 'Use main or a full commit SHA' >&2; exit 2; }
base=https://raw.githubusercontent.com/ilnur14evro-code/Tuigun/$ref
target=$HOME/Tuigun-current
stage=$(mktemp -d "$HOME/.Tuigun.stage.XXXXXXXX")
backup="$HOME/.Tuigun.rollback.$$"
[[ ! -e $backup && ! -L $backup ]] || { echo 'Rollback path occupied' >&2; exit 1; }
swapped=0
cleanup() {
    local rc=$?
    trap - EXIT
    if ((rc)) && [[ ! -e $target && ! -L $target ]] && [[ -e $backup || -L $backup ]]; then
        mv -T -- "$backup" "$target" || echo 'Restore previous installation manually from rollback directory' >&2
    fi
    [[ -d $stage ]] && rm -rf -- "$stage"
    exit "$rc"
}
trap cleanup EXIT
mkdir -p "$stage"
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
if [[ -e $target || -L $target ]]; then mv -T -- "$target" "$backup"; fi
if ! mv -T -- "$stage" "$target"; then
    echo 'Could not activate candidate; restoring previous installation' >&2
    [[ -e $backup || -L $backup ]] && mv -T -- "$backup" "$target"
    exit 1
fi
swapped=1
if [[ -L $backup ]]; then
    old=$(readlink -f -- "$backup" || :)
    rm -f -- "$backup"
    case "$old" in "$HOME"/Tuigun.build.*) rm -rf -- "$old" ;; esac
elif [[ -e $backup ]]; then
    rm -rf -- "$backup"
fi
echo 'Tuigun updated in place. Start: bash ~/Tuigun-current/run.sh'
