#!/usr/bin/env bash
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
scratch=$(mktemp -d "$PWD/expansion.XXXXXXXX") || exit 1
export HOME=$scratch WORLD_SEED=19840614
trap 'rm -f -- "$scratch"/.tuigun-*; rmdir -- "$scratch"' EXIT
source ./game.sh || exit 1
fail() { echo "FAIL $* $mode $notice"; exit 1; }
keys() { local cmd; for cmd in "$@"; do campaign_key "$cmd"; done; }
campaign_start || fail init
cols=33 rows=22
layout
((serial_person==131 && mate[1]>0 && ${#item_name[@]}==215)) || fail census
for ((i=5;i<=214;i++)); do
    ((item_mass[i] && item_w[i] && item_h[i])) || fail item
done
keys v 7 d f
((bag[6]==1)) || fail exchange
keys ' ' i u i
((water>80 && !bag[6])) || fail consume
keys v 1 2
((arm==1 && magazine==4 && rounds==14)) || fail reload
keys ' '
beast_x[1]=15 beast_y[1]=24 beast_hp[1]=30 beast_kind[1]=1
cells[24*96+15]=C
keys '!'
((magazine==3 && beast_hp[1]==30)) || fail cover
unset 'cells[24*96+15]'
beast_x[1]=15 beast_y[1]=24 rng=1
keys '!'
((magazine==2 && beast_hp[1]<30)) || fail shot
truck=1 fuel=4 metal=12
receive 4 || fail hammer
drive 96 || fail drive
((components[0]<100 && fuel==3)) || fail wear
components[0]=0
if drive 1; then fail breakdown; fi
keys v 5 f
((components[0]==45)) || fail service
keys ' '
shelter=2 braces=2
keys v 6 2
((!shelter && hp<100)) || fail collapse
keys ' '
well=1 shelter=2 braces=3 roof_hp=100 settlers=6
keys v 8 '!'
[[ $mode == succession && $generation == 1 ]] || fail confirmation
keys y
((generation==2 && year==2018 && births>0 && losses>0)) || fail dynasty
old=$serial_person
save_world || fail snapshot
campaign_start || fail read
((serial_person==old && births && generation==2 && components[0]==45 && arm==1)) || fail restored
echo 'PASS: supply grid, trade, weapons, cover, truck, collapse, family, succession, reload'
watching=1
street
campaign_start || fail training
brain_init
[[ ! $world_file && $generation == 1 ]] || fail isolation
draw >/dev/null
for cmd in buyW drink z; do
    brain_choose
    last_key=$cmd
    agent_act
    draw >/dev/null
done
((water>80 && wood && learned==3 && ${#output[@]}==288)) || fail agent
wood=4 stone=4
brain_choose; last_key=roof; agent_act; draw >/dev/null
((shelter==1 && learned==4)) || fail brain_build
echo 'PASS: campaign agent buys, drinks, salvages and builds under forced test actions'
# Predator-prey movement is governed by distance and line blocking.
px=15872 py=26112
locate
beast_hp=(0 10 5 0 0 0 0)
beast_kind=(0 1 3)
beast_x=(0 15 16)
beast_y=(0 20 20)
beast_alert=()
mobile_tick
((beast_hp[2]==0 && beast_hp[1]==13)) || fail hunt
town=-1 safe=0 at_home=0 covered=0
beast_x[1]=15 beast_y[1]=24
mobile_tick
[[ $mode == encounter && $focus == 1 ]] || fail contact
magazine=3
encounter_action 5
((magazine==2 && !enemy && !focus)) || fail fight
echo 'PASS: hunting, contact and ranged encounter'
