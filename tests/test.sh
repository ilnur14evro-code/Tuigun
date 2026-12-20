#!/usr/bin/env bash
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
PATH=/nonexistent
WORLD_SEED=19840614
source ./game.sh || exit 1
fail() { echo "FAIL $*" >&2; exit 1; }

cols=33 rows=22
layout
draw >/dev/null
[[ ${glyph[2112]} == @ && ${glyph[2112-195]} == W ]] || fail initial
action w; action w; action f
((py==24064 && bag[0]==1)) || fail pickup
action w; action a; action a; action a
((px==13824)) || fail wall
cast
[[ ${glyph[2111]} == + && ! ${glyph[2110]} ]] || fail closed
action f; cast
[[ ${glyph[2111]} == / && ${glyph[2110]} ]] || fail open
action a; action a
((px==11776)) || fail entry
for cols in 32 33 62 120; do
    layout; draw >/dev/null
    for row in "${next[@]}"; do
        [[ ${#row} == "$width" && $row != *[![:print:]]* ]] || fail ASCII
    done
done
key=$'\e'; decode_key <<< '[C'
[[ $key == d ]] || fail arrow
key=$'\e'; decode_key <<< '[<0;2;12M'
[[ $key == a ]] || fail touch
echo 'PASS: tiles, walls, sight, door, loot, monochrome ASCII, arrows, tap'
cols=33 rows=22 watching=1
brain_init; layout; draw >/dev/null
((${#signature}==49 && ${#pixels[@]}==25)) || fail senses
first=$signature
watch_input p; watch_input tick
((steps==0)) || fail pause
watch_input n; draw >/dev/null
((steps==1 && learned==1)) || fail step
if [[ $1 && -d $1 && ! -e $1/test.0 && ! -e $1/test.1 ]]; then
    brain_file=$1/test; brain_save
    weights="${output[*]}"; brain_init; brain_load
    [[ $learned == 1 && ${output[*]} == "$weights" ]] || fail checkpoint
fi
echo 'PASS: observer, pause, single step'
