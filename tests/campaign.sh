#!/usr/bin/env bash
# Keep the real player's saves outside every test, including crash tests.
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
scratch=$(mktemp -d "$PWD/campaign.XXXXXXXX") || exit 1
export HOME=$scratch WORLD_SEED=19840614
mkdir "$scratch/fresh" || exit 1
trap 'PATH=$old_path; rm -f -- "$scratch"/.tuigun-* "$scratch"/fresh/.tuigun-*; rmdir -- "$scratch/fresh" "$scratch"' EXIT
old_path=$PATH
PATH=/nonexistent
source ./game.sh || exit 1
fail() { printf 'FAIL %s | %s %s %s\n' "$*" "$clock_text" "$mode" "$notice" >&2; exit 1; }
keys() { local cmd; for cmd in "$@"; do campaign_key "$cmd"; done; }
save=$HOME/.tuigun-$seed.doors
loot_save=$HOME/.tuigun-$seed.loot
printf '0,0,716 o\n' > "$save"
printf '15,22 0\n' > "$loot_save"
street
campaign_start || fail import
cols=62 rows=40
layout
[[ ${cells[22*96+12]} == o && $bag_count == 1 ]] || fail migration
keys i u i
((water==100 && !bag_count)) || fail drinking
keys g j g y 2 g j g
((trust==1 && coins==44 && town==1)) || fail mail
keys g e g
((stone==4 && metal==2 && coins==40)) || fail service
keys z k 2 k
((bag[4]==1 && metal==1)) || fail hammer
keys y 4 z b 2 b
((shelter==1 && covered)) || fail roof
keys l t 1 t
((charge==30 && lamp==1)) || fail lamp
keys t 1 t
((!charge && !lamp)) || fail empty
keys g f g o x o
((!bag[0])) || fail stash
keys o f o
((bag[0])) || fail retrieve
keys b 8 b
((${#mods[@]}==1)) || fail masonry
save_world
old_px=$px old_time=$minutes
campaign_start || fail reload
((px==old_px && old_time==minutes && bag[0] && trust==1 && shelter==1 && ${#mods[@]}==1)) || fail persisted
keys b 8 b
((!${#mods[@]})) || fail dismantle
echo 'PASS: migration, market, mail, crafting, camp, flashlight, stash, walls, save'

# Walk through the imported open door, climb three floors, restart on the roof.
keys w w w a a a a a
((inside)) || fail doorway
old_px=$px
keys ,
((level==-1)) || fail cellar
keys . . .
((level==2)) || fail roof_access
campaign_start || fail level_load
((level==2)) || fail roof_save
keys , ,
((level==0 && px==old_px)) || fail floors
keys y 4
for cmd in '?' c b k g y t n o / m i; do
    keys "$cmd"
    draw >/dev/null
    ((${#next[@]}==height+4)) || fail "panel $cmd"
    keys "$cmd"
    [[ $mode == view ]] || fail "close $cmd"
done
echo 'PASS: walk through door, basement, upstairs, roof reload, menu sizes'

# Controlled stock for settlement progression and recovery after death.
wood=20 stone=20 metal=20 cloth=20
receive 3 || fail battery
keys b 2 3 4 5 6 b
((shelter==2 && stove && well && power && settlers==2)) || fail village
keys / 1 /
((settlers==4)) || fail recruit
keys k 3 4 5 k
((coat && mask && bike)) || fail equipment
water=100 food=100 energy=100
minutes=480
calendar
keys g j g y 2 g j j g y 3 g j j g y 1 g j g
((faction[0] && faction[1] && faction[2])) || fail circuit
keys / 3 /
((radio)) || fail radio
minutes=1439
calendar
advance 1
((day==1 && cargo)) || fail dispatch
advance 720
((!cargo && settlers>4)) || fail caravan
encounter_start
receive 1 || fail ration
keys 3
[[ $mode == view && $enemy == 0 ]] || fail escape
wound 20 4
receive 2 || fail med
use_item "$selected"
((hurts[4]==0)) || fail healing
hp=1 water=0
keys t 1
[[ $mode == death && -s $world_file.last-life ]] || fail death
save_world
campaign_start || fail reload_dead
[[ $mode == death ]] || fail lost_death
keys 1
((generation==2 && radio && shelter==2 && !bag_count)) || fail legacy
keys o f o
((bag[0])) || fail recover
save_world
printf 'partial\n' > "$world_file.$world_slot"
campaign_start || fail backup
((generation==2)) || fail snapshot
echo 'PASS: settlement, equipment, radio, caravans, encounter, treatment, legacy, fallback'

# A full run on a new save, using only actions available on the keyboard.
seed=19840614
world_file=
# Choose the same world seed but a second empty save prefix.
HOME=$scratch/fresh
# Test-only paths are prepared by the harness before it clears PATH.
px=15872 py=26112 pitch=0 angle=0 eye=1741
save= loot_save= level=0
street
campaign_start || fail fresh
draw >/dev/null
[[ ${glyph[2112-2*65]} == V && ${glyph[2112-3*65]} == W ]] || fail stacked_markers
keys z w w f z b 2 b
keys w w w w z
keys s s s s s s z
keys d d z a a
keys s s s s z w w w w
keys b 4 b
keys g j g y 2
keys g j e j g z
keys g e g
keys y 3
keys g j j g z
keys y 1 g j g
keys i u i
keys g s s s f g
keys b 2 3 5 6 b
keys / 1 3 /
((radio && generation==1 && hp>0 && settlers>=4 && quests==3)) || fail natural_route
echo 'PASS: fresh survivor to regional radio via keyboard commands'

# Check the longer projects with known resources, then cross the river.
wood=35 metal=32 stone=25
receive 4 || fail give_hammer
receive 0 || fail give_water
keys b r f f f f f ' '
((chapel==5)) || fail chapel
receive 1 || fail give_seed
keys / 5 6 /
((garden==1 && rail==1)) || fail farm_rail
minutes=$((day*1440+1439))
water=100 food=100 energy=100
advance 1
((stores[15,25,1]>0)) || fail harvest
old_cash=$coins
keys y 2
((coins==old_cash-3 && town==1)) || fail train
px=$((37*1024+600)) py=$((10*1024+512)) angle=9
stream; locate
if clear_at $((38*1024+250)) "$py"; then fail river; fi
keys k 9 k
clear_at $((38*1024+250)) "$py" || fail boat
boat=0 month=1
clear_at $((38*1024+250)) "$py" || fail frozen
minutes=$((529*1440))
calendar
[[ $date_text == 29.02.2000 ]] || fail "calendar $date_text"
mode=view
old_time=$minutes
keys '?' w s ' ' i i m m
((old_time==minutes)) || fail menu_time
keys r
((old_time+1==minutes)) || fail wait
echo 'PASS: chapel, harvest, rail, river, boat, ice, leap year, turn clock'
