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
# The foreground is stationary for two complete training rounds. With all
# weights reset to zero, only output biases can change. This proves that
# helpers actually apply a broadcast, not just their original forked copy.
brain_file= save= loot_save=
watching=1 paused=0 running=1 dirty=1
helper_count=3 batch_size=6
brain_init
pool_start
trap pool_stop EXIT
pids=("${helper_pid[@]}")
((${#pids[@]}==3)) || fail helper_count
base_seed=$seed base_x=$px base_y=$py
for ((j=0;j<200;j++)); do layer[j]=0; done
for ((j=0;j<out_count;j++)); do output[j]=0; done
pool_tick
pool_collect 8 || fail worker_timeout
((contributors==3)) || fail missing_worker
for ((j=0;j<200;j++)); do ((summed[j]==0)) || fail stale_broadcast; done
# Force an exact, bounded update independent of random policies.
summed[0]=8 summed[200]=-8
layer[0]=9
pool_merge
((layer[0]==11 && output[0]==-2)) || fail merge
pool_send
pool_collect 8 || fail worker_timeout
pool_merge
((shared_steps==36 && sync_rounds==2 && lifetime_xp==36 && learned==0)) || fail parallel_rate
((seed==base_seed && px==base_x && py==base_y)) || fail worker_isolation
for i in 1 2 3; do ((received[i]==12)) || fail missed_round; done
watch_input p
pool_tick
((dispatched==2 && paused)) || fail worker_pause
pool_stop
trap - EXIT
for pid in "${pids[@]}"; do
    if kill -0 "$pid" 2>/dev/null; then fail helper_exit; fi
done
if [[ $1 && -d $1 && ! -e $1/batched.0 && ! -e $1/batched.1 && ! -e $1/legacy.0 ]]; then
    brain_file=$1/batched
    history[0]=$first
    brain_save || fail worker_snapshot
    brain_init; brain_load
    ((learned==0 && lifetime_xp==36)) || fail background_only_save
    lifetime_xp=54
    brain_save || fail next_round_save
    brain_init; brain_load
    ((lifetime_xp==54)) || fail newest_round
fi
echo 'PASS: three helpers, broadcasts, aggregation, pause, clean exit'
