calendar() {
    local d=$((minutes/1440)) temp_roll
    # 18 September 1998 is day 260, counted from zero.
    ((day=d,hour=minutes/60%24,d+=260,year=1998))
    while :; do
        month_days[2]=28
        if ((year%4==0 && (year%100 || year%400==0))); then month_days[2]=29; fi
        ((d<337+month_days[2])) && break
        ((d-=337+month_days[2],year++))
    done
    month=1
    while ((d>=month_days[month])); do ((d-=month_days[month],month++)); done
    ((date_day=d+1,night=hour<6 || hour>=20))
    local climate=(0 -17 -12 -3 6 13 19 23 19 9 2 -6 -14)
    ((temp_roll=((minutes/360+seed)*1103515245+12345)&2147483647,
      temp=climate[month]+(temp_roll>>12)%9-4-night*6,
      weather=(temp_roll>>16)%6,weather=weather>3?0:weather))
    if ((weather==2 && temp<=0)); then weather=4; fi
    printf -v clock_text '%02d:%02d' "$hour" "$((minutes%60))"
    printf -v date_text '%02d.%02d.%04d' "$date_day" "$month" "$year"
}

locate() {
    local i
    ((gx_player=px>>10,gy_player=py>>10,
      at_home=(gx_player-home_x)**2+(gy_player-home_y)**2<=9,
      hazard=((cx*17+cy*31+seed)%7==0 && (cx!=0 || cy!=0))))
    town=-1
    for i in 0 1 2; do
        if (((gx_player-town_x[i])**2+(gy_player-town_y[i])**2<=36)); then
            town=$i hazard=0
            break
        fi
    done
    room_at_camera
    ((covered=(inside && level!=2) || (at_home && shelter>0)))
    if ((level)); then hazard=0 town=-1 at_home=0; fi
    zone_at_player
    return 0
}

wound() {
    local damage=$1 part=$2
    ((hurts[part]+=damage,injury_count++,stress+=10,stress=stress>100?100:stress,
      pain+=damage,pain=pain>100?100:pain,bleeding+=damage/9,bleeding=bleeding>8?8:bleeding))
    harm "$damage" "${3:-13}"
    if ((hurts[0]>=45)); then hp=0 cause=2
    elif ((hurts[1]>=65)); then hp=0 cause=3; fi
    notice="Wound: ${parts[part]} -$damage HP"
    log_event 5 "$damage"
}

# Every action advances the same calendar. Long journeys are split at
# hour boundaries, so resting cannot bypass a caravan or midnight.
advance() {
    local previous_phase=$phase previous_settlers=$settlers remain=$1 rest=${2:-0} chunk old_hour old_day
    locate
    if [[ $3 == 1 ]]; then covered=0 town=-1 at_home=0; fi
    if [[ $3 == 2 ]]; then covered=1; fi
    while ((remain>0 && hp>0)); do
        ((chunk=60-minutes%60,chunk=remain<chunk?remain:chunk,
          old_hour=minutes/60,old_day=minutes/1440,minutes+=chunk,remain-=chunk))
        if ((lamp)); then
            ((charge-=chunk))
            if ((charge<=0)); then charge=0 lamp=0 notice='Battery empty'; fi
        fi
        if ((minutes/60!=old_hour)); then
            calendar
            if ((old_day!=day)); then daily_world; fi
            hourly_world
            regional_hour
            ((food-=3,water-=4+(temp>22)*2,energy-=3+(grams>5000)+(hurts[4]+hurts[5]>0)))
            if ((rest)); then ((energy+=covered?19:10)); fi
            if ((covered)); then
                ((wet-=18,cold-=10))
                if ((at_home && stove)); then ((cold-=20)); fi
            else
                if ((weather==2 || weather==4)); then ((wet+=coat?5:22)); else ((wet-=6)); fi
                if ((temp+coat*15-wet/10<3)); then ((cold+=10)); else ((cold-=8)); fi
            fi
            if ((hazard)); then ((dose+=mask?1:7)); else ((dose-=1)); fi
            ((stress+=(night && !covered)*3+(food<20)*2-rest*6-covered,
              morale+=rest*2+(food>70)-(water<25)*3-(stress>60)*2,
              energy-=(stress>70)+(morale<25)))
            local stat
            for stat in food water energy wet cold dose morale stress; do
                if ((${!stat}<0)); then printf -v "$stat" 0; fi
                if ((${!stat}>100)); then printf -v "$stat" 100; fi
            done
            body_hour "$rest"
            if ((hp<=0)); then break; fi
            if ((rest && remain>0 && (bleeding>=3 || oxygen<35 || phase==2 && previous_phase!=2))); then
                notice="Rest interrupted"; break
            fi
            if ((rest && food>30 && water>30 && cold<50 && dose<60 && hp>0)); then
                ((hp+=2,hp=hp>100?100:hp))
            fi
            if ((!safe && !covered && !at_home && minutes>=next_risk)); then
                rand_below 10
                ((next_risk=minutes+120))
                if ((roll_value<2+night && !enemy && hp>0)); then
                    if [[ $3 == 1 ]]; then
                        rand_below 6
                        wound "$((12-5*(bag[4]>0)))" "$roll_value"
                    else
                        encounter_start
                        break
                    fi
                fi
            fi
        fi
    done
    calendar
    if ((previous_settlers!=settlers || settlers!=registered_settlers)); then
        census
        registered_settlers=$settlers
    fi
    if [[ ! $3 && $mode != death ]] && ((hp>0 && !level)); then
        citizens_move
        if [[ $mode == view ]]; then mobile_tick; fi
    fi
    if ((hp<=0)); then
        ((cause)) || cause=1
        hp=0 mode=death lamp=0 enemy=0
        log_event 6 "$generation"
    fi
    return 0
}

use_item() {
    local n=$1 k i
    if [[ ! ${carried[n]} ]]; then notice='No item'; return; fi
    k=${carried[n]}
    if [[ ${freshness[n]} ]] && ((minutes-freshness[n]>(temp>18?1440:4320))); then
        ((poison+=30))
        remove_item "$n"; advance 2; notice="Spoiled! Tox +30"; return
    fi
    case $k in
        0) if ((water==100)); then notice='Already hydrated'; return; fi
           ((water+=45,water=water>100?100:water)) ;;
        1) if ((food==100)); then notice='Already fed'; return; fi
           ((food+=40,food=food>100?100:food)) ;;
        2) if ((hp==100 && !injury_count && !bleeding && !infection)); then notice='No wounds'; return; fi
           bleeding=0; ((infection=infection>20?infection-20:0,pain/=2))
           ((hp+=25,hp=hp>100?100:hp))
           for i in "${!hurts[@]}"; do
               if ((hurts[i]>0)); then hurts[i]=0; break; fi
           done
           injury_count=0
           for i in "${hurts[@]}"; do ((injury_count+=i>0)); done ;;
        3) if ((charge>=180)); then notice='Battery full'; return; fi
           charge=180 ;;
        4) notice='Hammer: use B to build'; return ;;
        *) consume_supply "$k" ;;
    esac
    remove_item "$n"
    notice="Used ${item_name[k]}"
    advance 2
}

inherit_world() {
    death_x=$((gx_player-level*98304)) death_y=$gy_player death_level=$level
    local n i key
    for n in "${!carried[@]}"; do
        key="$gx_player,$gy_player,${carried[n]}"
        ((stores[$key]++))
        remove_item "$n"
    done
    ((generation++,start_day=day,px=home_x*1024+512,py=home_y*1024+512))
    hp=100 food=70 water=70 energy=95 wet=0 dose=0 cold=0 hurts=() injury_count=0
    wood=0 stone=0 cloth=0 metal=0 coins=8 tool_wear=0 stress=0 morale=65 coat=0 mask=0 skill=0
    body_init
    angle=0 pitch=0 eye=1741 lamp=0 charge=45 mode=view level=0
    reload_area
    locate
    focus=0
    mob_start
    log_event 4 "$generation"
    notice='New survivor. Gear at last death'
}

