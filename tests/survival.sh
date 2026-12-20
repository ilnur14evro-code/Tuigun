#!/usr/bin/env bash
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
export WORLD_SEED=19840614
source ./game.sh || exit 1
watching=1
campaign_start || exit 1
fail() { echo "FAIL $*" >&2; exit 1; }
for kind in {4..12}; do
    body_init
    hp=1 energy=90 food=90 water=90 cold=0 dose=0 covered=1 level=0
    case $kind in
        4) bleeding=4 ;;
        5) water=0 ;;
        6) food=0 ;;
        7) cold=90 ;;
        8) warmth=100 ;;
        9) infection=80 ;;
        10) poison=80 ;;
        11) dose=80 ;;
        12) level=-1 oxygen=12 ;;
    esac
    body_hour 0
    ((hp<=0 && cause==kind)) || fail "cause $kind got $cause"
done
level=0 hp=100
body_init
wound 12 3
((hp>0 && bleeding)) || fail warning
receive 2; use_item "$selected"
((!bleeding && !infection)) || fail treatment
wound 45 0; advance 1
[[ $mode == death && $cause == 2 ]] || fail head
inherit_world
((hp==100 && alertness==100 && cause==0)) || fail inherit
bleeding=4
start=$minutes
advance 480 1
((minutes-start<=60 && hp>0)) || fail interrupt
echo 'PASS: body, cause attribution, treatment, death, recovery, interrupted rest'
