# Public body readings are game units, including the neutral temperature of 50.
v2_fields=${#state_fields[@]}
state_fields+=(stamina fatigue sleep_need pain bleeding infection poison oxygen warmth alertness
    cause critical phase crisis district cooldown relations)
index_fields+=(sickness freshness)
causes=(NONE HEALTH HEAD TORSO BLEEDING DEHYDRATION STARVATION COLD HEAT INFECTION POISON RADIATION HYPOXIA CREATURE STORM INDUSTRIAL)
phases=(Calm Tension Crisis Recovery)
zones=(Town Forest Ruins Industry Road Underground)
body_init() {
    life_history=() life_steps=0
    stamina=100 fatigue=0 sleep_need=0 pain=0 bleeding=0 infection=0 poison=0
    oxygen=100 warmth=50 alertness=100 cause=0 critical=-1
}
survival_init() {
    body_init
    phase=0 crisis=0 district=0 cooldown=0 relations=0
    sickness=(0 0 0) freshness=()
}

zone_at_player() {
    local slot=$((((cy%3+3)%3)*3+(cx%3+3)%3))
    zone=4
    if ((level<0)); then zone=5
    elif ((town>=0)); then zone=0
    elif ((forest[slot])); then zone=1
    elif ((hazard)); then zone=3
    elif ((inside)); then zone=2; fi
    safe=$((town>=0 && population[town]>0 && !(phase==2 && district==town)))
}

# Update only three remote districts. Event timing never modifies enemy stats.
regional_hour() {
    local i pressure active=0 k
    for i in 1 2 3 4 5 6; do ((beast_alert[i]>0)) && ((active++)); done
    if ((cooldown>0)); then ((cooldown--)); return 0; fi
    case $phase in
        0)
            ((pressure=(day-start_day>1)+active+(${#searched[@]}>10)+(weather>=2)+
              (stock[1]<2)+(stock[6]<2)+(stock[11]<2)+(relations<0)))
            if ((day>start_day || hour>=18)); then
                rand_below 12
                if ((roll_value<=pressure)); then
                    phase=1 cooldown=3
                    rand_below 3; district=$roll_value
                    crisis=$((1+(day+district+seed)%3))
                    log_event 23 "$district"
                fi
            fi ;;
        1)
            phase=2 cooldown=5
            ((k=district*5+1,stock[k]/=2))
            if ((crisis==1)); then ((sickness[district]+=12)); fi
            notice="Emergency: ${town_name[district]}"
            log_event 24 "$district" ;;
        2) phase=3 cooldown=8 ;;
        3) phase=0 crisis=0 cooldown=18 ;;
    esac
    zone_at_player
}

regional_day() {
    local i n k
    for i in 0 1 2; do
        ((k=i*5+1,stock[k]-=stock[k]/(temp>15?5:12)))
        if ((sickness[i]>0)); then
            for n in "${!origin[@]}"; do
                ((origin[n]==i && health[n]>1 && (n+day)%4==0)) && ((health[n]--))
            done
            ((sickness[i]--))
        fi
    done
    ((relations=faction[0]+faction[1]+faction[2]-(stock[1]<2)-(stock[6]<2)-(stock[11]<2)))
    return 0
}

harm() {
    if ((hp>0 && $1>0)); then
        ((hp-=$1))
        if ((hp<=0)); then cause=$2; fi
    fi
}

body_hour() {
    local rest=$1 v
    ((sleep_need+=rest?-18:4,fatigue+=rest?-17:2+(energy<25)*3,
      stamina+=rest?40:12,pain+=bleeding?2:-2,
      infection+=bleeding?4:-1,poison-=3,oxygen+=level<0?-13:22,
      warmth+=(50-warmth)/3))
    if ((!covered)); then
        ((warmth-=(temp<0)*9+(wet>40)*4-coat*3))
        ((temp>22)) && ((warmth+=9+(water<20)*5))
        ((weather==4 && wet>70)) && harm 2 14
    fi
    if ((town>=0 && sickness[town]>0 && !mask)); then ((infection+=6)); fi
    if ((zone==3 && !mask)); then ((poison+=11)); fi
    if ((town==district && phase==2)); then
        case $crisis in
            2) ((covered)) || harm 3 14 ;;
            3) ((mask)) || { ((poison+=15)); harm 2 15; } ;;
        esac
    fi
    for v in fatigue sleep_need stamina pain infection poison oxygen warmth; do
        if (("${!v}"<0)); then printf -v "$v" 0; elif (("${!v}">100)); then printf -v "$v" 100; fi
    done
    ((alertness=100-pain/3-sleep_need/3-fatigue/4-(oxygen<30)*40-(hp<25)*15,
      alertness=alertness<0?0:alertness))
    harm "$bleeding" 4
    if ((bleeding==1 && hour%3==0)); then bleeding=0; fi
    ((water==0)) && harm 10 5
    ((food==0)) && harm 5 6
    ((energy==0)) && harm 3 1
    ((cold>=75 || warmth<=18)) && harm 5 7
    ((warmth>=80)) && harm 6 8
    ((infection>=55)) && harm 6 9
    ((poison>=50)) && harm 6 10
    ((dose>=60)) && harm 4 11
    ((oxygen<25)) && harm 12 12
    if ((critical<0 && (hp<30 || oxygen<35 || !water || infection>=55 || bleeding>=4))); then critical=$minutes; fi
    return 0
}

body_panel() {
    panel "$date_text $clock_text ${zones[zone]}" "HP$hp Food$food Water$water En$energy" \
      "Head ${hurts[0]:-0} Torso ${hurts[1]:-0} Pain $pain" "Arms ${hurts[2]:-0}/${hurts[3]:-0} Legs ${hurts[4]:-0}/${hurts[5]:-0}" \
      "Air$oxygen Heat$warmth Bleed$bleeding Rad$dose" "Inf$infection Tox$poison Sleep$sleep_need Fat$fatigue" \
      "Sta$stamina Stress$stress Alert$alertness" "${phases[phase]} ${town_name[district]}  D Details"
}
