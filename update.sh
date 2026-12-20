#!/usr/bin/env bash
# Network and file utilities are used only by this optional installer.
set -eu
ref=${1:-main}
[[ $ref == main || $ref =~ ^[0-9a-f]{40}$ ]] || exit 2
base=https://raw.githubusercontent.com/ilnur14evro-code/Tuigun/$ref
target=$HOME/Tuigun-current
if [[ -e $target && ! -L $target ]]; then
    echo "$target already exists. Installation stopped." >&2
    exit 1
fi
dir=$(mktemp -d "$HOME/Tuigun.build.XXXXXXXX")
cd "$dir"
mkdir core world render tests systems
for file in systems/{state,time,work,region,interface,frontier,life,fieldwork}.sh game.sh config.sh core/{engine,input}.sh render/{field,screen}.sh world/street.sh tests/test.sh tests/campaign.sh tests/expansion.sh README.md update.sh; do
    curl -fsSL --retry 2 "$base/$file" -o "$file"
done
bash tests/test.sh
bash tests/campaign.sh
bash tests/expansion.sh
ln -sfn "$dir" "$target"
echo "Installed in $dir"
echo 'Run: bash ~/Tuigun-current/game.sh'
