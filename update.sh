#!/usr/bin/env bash
set -eu
ref=${1:-main}
[[ $ref == main || $ref =~ ^[0-9a-f]{40}$ ]] || exit 2
base=https://raw.githubusercontent.com/ilnur14evro-code/Tuigun/$ref
target=$HOME/Tuigun-current
if [[ -e $target && ! -L $target ]]; then echo "Keep existing directory $target; stopped." >&2; exit 1; fi
dir=$(mktemp -d "$HOME/Tuigun.build.XXXXXXXX")
cd "$dir"
mkdir core world render tests systems ai
curl -fsSL --retry 2 "$base/SHA256SUMS" -o SHA256SUMS
while read -r digest file; do
    [[ $digest =~ ^[a-f0-9]{64}$ && $file =~ ^((core|world|render|tests|systems|ai)/)?[a-zA-Z0-9_-]+[.][a-z]+$ ]] || exit 1
    curl -fsSL --retry 2 "$base/$file" -o "$file"
done < SHA256SUMS
sha256sum -c SHA256SUMS
bash install.sh
ln -sfn "$dir" "$target"
echo 'Run: bash ~/Tuigun-current/run.sh play'
