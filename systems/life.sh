# Persistent personal records. IDs are never reassigned, including after death.
names=(Vera Ilya Oleg Anna Boris Dina Lev Mila Pavel Timur Irina Olga Denis Lena Alina Ruslan)
roles=(Medic Mason Mechanic Farmer Scout Baker)
tasks=(Sleep Work Eat Recover Study Migrate)
town_name[3]=Camp
declare -A integrity
base_fields=${#state_fields[@]}
state_fields+=(serial_person census_year births losses moves focus rounds magazine arm wear braces roof_hp dynasty)
index_fields+=(origin born parent mate health wealth vocation memory intent nx ny kin affection departed
 beast_x beast_y beast_hp beast_kind beast_alert components research)
map_fields+=(integrity)

new_person() {
    local t=$1 age=$2 p=${3:-0} n
    ((n=++serial_person,origin[n]=t,born[n]=year-age,parent[n]=p,
      kin[n]=p?kin[p]:n,health[n]=100,wealth[n]=n%15,vocation[n]=n%6,
      nx[n]=town_x[t]+n%3-1,ny[n]=town_y[t]+n%7-3))
    ((n<=3)) && ((vocation[n]=n-1,nx[n]=town_x[t],ny[n]=town_y[t]-2))
    if ((p)); then ((births++,memory[p]++,memory[mate[p]]++)); fi
    return 0
}

# Link a household only when neither member has an existing partner.
pair_people() {
    local n p t
    local -a available
    for n in "${!origin[@]}"; do
        ((health[n]>0 && !mate[n] && year-born[n]>=18)) || continue
        ((t=origin[n],p=available[t]))
        if ((p && kin[p]!=kin[n] && parent[n]!=p && parent[p]!=n &&
             (!parent[p] || mate[parent[p]]!=n) && (!parent[n] || mate[parent[n]]!=p))); then
            ((mate[n]=p,mate[p]=n,available[t]=0))
        else available[t]=$n; fi
    done
}

# Reconcile recruitment, departures and chapel immigration with the register.
census() {
    local n t p
    local -a have=(0 0 0 0) want=("${population[@]}" "$settlers")
    town_x[3]=$home_x town_y[3]=$home_y
    for n in "${!origin[@]}"; do
        ((health[n]>0)) && ((have[origin[n]]++))
    done
    for t in 0 1 2 3; do
        while ((have[t]<want[t])); do
            new_person "$t" "$((18+(serial_person*13+seed)%43))"
            ((have[t]++))
        done
        for ((n=serial_person;have[t]>want[t] && n>0;n--)); do
            ((origin[n]==t && health[n]>0)) || continue
            ((p=mate[n],health[n]=-1,departed[n]=year,have[t]--,moves++))
            ((p)) && mate[p]=0
        done
    done
}

life_start() {
    local t
    if ((!serial_person)); then
        census_year=$year
        for t in 0 1 2; do new_person "$t" "$((36+t*4))"; done
        census
        pair_people
    fi
    town_x[3]=$home_x town_y[3]=$home_y
    citizen=1
}

# A work cycle per resident. The distant simulation uses annual aggregates
# during succession instead of replaying every hour.
people_tick() {
    local annual=${1:-0} n t age p to hungry job count
    local -a total=(0 0 0 0) workers=(0 0 0 0)
    census
    if ((year>census_year)); then annual=1; census_year=$year; pair_people; fi
    for n in "${!origin[@]}"; do
        ((health[n]>0)) || continue
        ((t=origin[n],age=year-born[n],job=vocation[n],
          hungry=t==3?(!well || !shelter):(!stock[t*5] || !stock[t*5+1])))
        if ((annual && hungry && n%4==year%4 && t<3)); then
            ((to=(t+1)%3))
            if ((stock[to*5+1]>1 && !mate[n] && age>=18)); then
                ((moves++,origin[n]=to,t=to,intent[n]=5,memory[n]++,hungry=0))
            fi
        fi
        ((health[n]+=hungry?(annual?-16:-2):2,health[n]=health[n]>100?100:health[n]))
        if ((health[n]<=0 || age>=68+(n*7+seed)%21)); then
            ((health[n]=0,departed[n]=year,losses++,p=mate[n]))
            ((p)) && ((mate[p]=0,memory[p]++))
            continue
        fi
        ((total[t]++))
        if ((health[n]<40)); then intent[n]=3
        elif ((age<16)); then intent[n]=4
        elif ((hungry)); then intent[n]=2
        else
            ((intent[n]=1,workers[t]++,wealth[n]+=1+affection[n]/5))
            if ((t<3 && (n+day)%9==0)); then
                ((stock[t*5+(job==3?1:job%5)]++))
            fi
        fi
        ((memory[n]++,p=mate[n]))
        if ((annual && p>n && age>=19 && age<43 && year-born[p]<52 &&
             !hungry && (n+year)%6==0 && total[t]<140)); then
            new_person "$t" 0 "$n"
            ((total[t]++))
        fi
    done
    for t in 0 1 2; do
        population[t]=${total[t]}
        ((research[t]+=workers[t]/8,treasury[t]+=workers[t]/3))
    done
    settlers=${total[3]}
    if ((annual)); then
        log_event 19 "$births"
        log_event 20 "$losses"
    fi
    return 0
}

# Local movement towards home, work, school or food. Far towns advance
# statistically and do not perform collision checks against an unloaded ring.
citizens_move() {
    local n t tx ty x y k j
    ((level)) && return
    for n in "${!origin[@]}"; do
        ((health[n]>0)) || continue
        ((t=origin[n],tx=town_x[t],ty=town_y[t]))
        (((tx-gx_player)**2+(ty-gy_player)**2<=225)) || continue
        if ((hour<7 || hour>=21)); then ((intent[n]=0,ty+=3))
        elif ((health[n]<40)); then ((intent[n]=3,ty-=2))
        elif ((hour==12)); then ((intent[n]=2,ty++))
        elif ((year-born[n]<16)); then ((intent[n]=4,ty-=3))
        else ((intent[n]=1,ty+=vocation[n]-3)); fi
        ((tx+=n%3-1,x=nx[n],y=ny[n]))
        if (((x-tx)**2+(y-ty)**2>100)); then x=$tx y=$ty; fi
        if ((x!=tx)); then ((x+=x<tx?1:-1)); elif ((y!=ty)); then ((y+=y<ty?1:-1)); fi
        ((k=((y%96+96)%96)*96+(x%96+96)%96))
        [[ ${cells[k]} == [BCMDLT] ]] || { nx[n]=$x; ny[n]=$y; }
    done
}

civic_panel() {
    local n=$citizen t=${origin[citizen]} status
    status=${tasks[intent[n]]}
    ((health[n]<=0)) && status=Gone
    panel "CENSUS $year #$n ${names[(n-1)%16]}" "${town_name[t]} ${roles[vocation[n]]} $status" \
      "Age $(((departed[n]?departed[n]:year)-born[n])) HP ${health[n]} Cash ${wealth[n]}" "Parent ${parent[n]:-0} Partner ${mate[n]:-0}" \
      "Family ${kin[n]} Memory ${memory[n]:-0}" "Bond ${affection[n]:-0} F Share food" \
      "Born $births Lost $losses Moved $moves" "Arrows browse  ! Succession"
}

civic_action() {
    local n=$citizen
    case $1 in
        w|a) ((citizen=(citizen+serial_person-2)%serial_person+1)) ;;
        s|d) ((citizen=citizen%serial_person+1)) ;;
        f)
            if ((health[n]<=0 || level || (nx[n]-gx_player)**2+(ny[n]-gy_player)**2>36)); then notice='Resident out of reach'; return; fi
            take_kind 1 || { notice='Need ration'; return; }
            ((affection[n]+=2,memory[n]++,trust++,health[n]=100))
            advance 10 ;;
        '!') mode=succession ;;
    esac
}

succession() {
    local i t
    if ((!at_home || !shelter || !well || !settlers)); then notice='Need village, roof and well'; return; fi
    for ((i=0;i<20;i++)); do
        ((minutes+=(365+((year+1)%4==0 && ((year+1)%100 || (year+1)%400==0)))*1440))
        calendar
        for t in 0 1 2; do
            ((stock[t*5]+=population[t]/12+1,stock[t*5+1]+=research[t]/50+2,
              stock[t*5+1]-=population[t]/14,
              stock[t*5+1]=stock[t*5+1]<0?0:stock[t*5+1]))
        done
        people_tick 1
        weathering
    done
    ((dynasty++,cargo=0,contract=0,next_risk=minutes+120))
    inherit_world
    log_event 21 "$year"
    notice="Year $year. New generation"
}
