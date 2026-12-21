#!/usr/bin/env bash
# Private line protocol. World data stays in this process. No game saves here.
cd -- "${BASH_SOURCE[0]%/*}/.." || exit 1
source ./game.sh || exit 1
watching=1 training_worker=1
campaign_start || exit 1
# The seed generator reserves this street. Require both the spawn tile and
# a continuous way out of the starting block before serving a new world.
for ((row=25;row<32;row++)); do
    [[ ${cells[row*96+15]} == [BCMDLT] ]] && exit 3
done
controls=(w s a d j x f z drink eat heal rest buyW buyF sell roof well fill mail home stove power found fire novaya rudnik most service cell bandage reload buyMed l . , r craft_tool aid recruit radio)
scenario=${1:-endless}
sense() {
    local y x picture= line
    cast
    for ((y=-4;y<=4;y++)); do
        line=
        for ((x=-4;x<=4;x++)); do line+=${glyph[2112+y*65+x]:- }; done
        picture+=$line
    done
    # Public gauges (body screen, bag, clock, equipment, local movement).
    printf '%s|%s|%s|%s\n' "$picture" "$hp $water $food $energy $stamina $fatigue $sleep_need $pain $stress $bleeding $infection $poison $dose $oxygen $warmth $alertness ${hurts[0]:-0} ${hurts[1]:-0} ${hurts[2]:-0} ${hurts[3]:-0} ${hurts[4]:-0} ${hurts[5]:-0} $coins $wood $stone $metal ${bag[0]:-0} ${bag[1]:-0} ${bag[2]:-0} $magazine $elapsed $move_x $move_y $floor_step $combat" "$outcome" "$reason"
}
elapsed=0 move_x=0 move_y=0 floor_step=0 combat=0 outcome=RUN reason=NONE
sense
while IFS= read -r choice; do
    [[ $choice =~ ^([0-9]|[1-3][0-9])$ ]] || exit 2
    before_time=$minutes old_x=$px old_y=$py old_floor=$level
    last_key=${controls[choice]}
    if ((alertness<10 && !enemy)); then advance 60 1
    elif ((enemy)); then encounter_action "$((choice%5+1))"
    else
        case $last_key in
            craft_tool) craft 2 ;;
            aid) council 4 ;;
            recruit) council 1 ;;
            radio) council 3 ;;
            *) agent_act ;;
        esac
    fi
    if ((minutes==before_time && hp>0)); then advance 1; fi
    ((elapsed=minutes-480,combat=enemy>0,floor_step=level-old_floor,
      move_x=(px-old_x)/1024-floor_step*98304,move_y=(py-old_y)/1024))
    # A long trip is a discontinuity, never disclose its destination.
    if [[ $last_key == home || $last_key == novaya || $last_key == rudnik || $last_key == most ]] && ((move_x || move_y)); then
        move_x=0 move_y=0 floor_step=9
    fi
    if ((hp<=0)); then outcome=DEATH reason=${causes[cause]}
    elif [[ $scenario == day ]] && ((elapsed>=1440)); then
        # Surviving a day alone is not a completed field-survival task.
        # Exploration, field work and basic health are required for success.
        if ((${#searched[@]}>=2 && hp>=30 && food>=20 && water>=20)); then
            outcome=SUCCESS reason=COMPLETE
        else
            outcome=DEFEAT reason=NO_FIELD_PROGRESS
        fi
    elif [[ $scenario == signal ]]; then
        if ((radio && elapsed<=10080)); then outcome=SUCCESS reason=COMPLETE
        elif ((elapsed>=10080)); then outcome=DEFEAT reason=WINDOW_CLOSED; fi
    fi
    sense
    [[ $outcome == RUN ]] || break
done
exit 0
