daily_world() {
    local i k from to
    for i in 0 1 2; do
        ((k=i*5))
        if ((population[i]<=0)); then
            if ((day%5==0)); then population[i]=3; else continue; fi
        fi
        ((stock[k]+=2,stock[k+1]+=1,stock[k+i+1]+=2))
        if ((stock[k+1]>=2 && stock[k]>=2)); then
            ((stock[k]-=2,stock[k+1]-=2,treasury[i]+=6))
        else ((population[i]--)); fi
        if ((i==0 && power)); then ((stock[k+1]+=2)); fi
    done
    regional_day
    people_tick
    weathering
    if ((garden && month>=4 && month<=10 && well)); then
        local pantry="$home_x,$home_y,1"
        ((stores[$pantry]+=garden))
    fi
    if ((settlers)); then
        if ((shelter>=2 && well && stove)); then
            ((wood+=settlers,coins+=settlers*2))
            ((settlers<20)) && ((settlers++))
        else ((settlers--)); fi
    fi
    if ((shelter && day%7==0 && !power)); then ((shelter--)); log_event 7 "$shelter"; fi
    ((from=day%3,to=(from+1)%3,k=from*5+from+1))
    if ((stock[k]>=2 && population[from] && population[to])); then
        ((cargo=from+1,destination=to,arrival=day*1440+720,stock[k]-=2))
        log_event 8 "$to"
    fi
}

hourly_world() {
    if ((cargo && minutes>=arrival)); then
        rand_below 10
        if ((roll_value+relations>0 || power)); then
            ((stock[destination*5+cargo]+=2))
            if ((sickness[cargo-1]>2)); then sickness[destination]=4; fi
            log_event 9 "$destination"
        else log_event 10 "$destination"; fi
        cargo=0
    fi
}

prices() {
    local base=(5 7 9 10 18)
    ((product=town*5+market_kind,
      price=base[market_kind]+12/(stock[product]+1)+night*2-(faction[town]>=3),
      sell_price=price*2/3))
}

trade() {
    local key=$1
    ((town>=0)) || { notice='Outside trading post'; return; }
    case $key in
        w|a) ((market_kind=(market_kind+4)%5)); return ;;
        s|d) ((market_kind=(market_kind+1)%5)); return ;;
    esac
    if ((hour<7 || hour>=21 || !population[town])); then notice='Market closed 21-07'; return; fi
    if ((phase==2 && district==town)); then notice="Market evacuated"; return; fi
    prices
    case $key in
        f)
            if ((coins<price || stock[product]<1)); then notice='No funds or stock'; return; fi
            receive "$market_kind" || return
            ((stock[product]--,coins-=price,treasury[town]+=price))
            notice="Bought ${item_name[market_kind]}" ;;
        x)
            if ((treasury[town]<sell_price)) || ! take_kind "$market_kind"; then notice='No item or buyer funds'; return; fi
            ((coins+=sell_price,treasury[town]-=sell_price,stock[product]++))
            notice="Sold ${item_name[market_kind]}" ;;
        j)
            if ((contract==0)); then
                ((contract=(town+1)%3+1))
                notice="Deliver mail to ${town_name[contract-1]}"
            elif ((contract==town+1)); then
                ((coins+=20,trust++,faction[town]++,quests++))
                contract=0
                log_event 11 "$town"
                notice='Mail delivered +20'
            else notice="Go to ${town_name[contract-1]}"; return; fi ;;
        e)
            case $town in
                0) if ((coins<6)); then notice='Need 6 coins'; return; fi
                   ((coins-=6,hp+=35,hp=hp>100?100:hp,dose=dose>20?dose-20:0))
                   hurts=() injury_count=0 infection=0 bleeding=0 poison=0 pain=0 notice='Doctor treated you' ;;
                1) if ((coins<4)); then notice='Need 4 coins'; return; fi
                   ((stone+=4,metal+=2,coins-=4)); notice='Stone +4 Metal +2' ;;
                2) if ((coins<4)); then notice='Need 4 coins'; return; fi
                   ((fuel+=3,coins-=4)); notice='Fuel +3' ;;
            esac ;;
        *) return ;;
    esac
    advance 5
}

travel() {
    local route=$1 tx ty dx1 dy1 metres cost
    case $route in
        1|2|3) tx=${town_x[route-1]} ty=${town_y[route-1]} ;;
        4) tx=$home_x ty=$home_y ;;
        *) return ;;
    esac
    ((dx1=tx-gx_player,dy1=ty-gy_player,
      metres=(dx1<0?-dx1:dx1)+(dy1<0?-dy1:dy1)))
    if ((phase==2 && route==district+1)); then notice="Route closed"; return; fi
    if ((!metres)); then notice='Already here'; return; fi
    if ((metres>1500)); then notice='Too far. Return within 1500m'; return; fi
    if ((rail && town>=0 && route<4 && coins>=3)); then
        ((cost=30+(60-minutes%60)%60,coins-=3))
        advance "$cost" 0 2
    else
    ((cost=metres/2+10))
    if drive "$metres"; then ((cost=cost/8+5))
    elif ((bike)); then ((cost=cost/3+5,bike--)); fi
    if ((month==1 || month==2)); then ((cost+=cost/2)); fi
    if ((weather==2)); then ((cost+=cost/4)); fi
    advance "$cost" 0 1
    fi
    ((hp>0)) || return
    ((px=tx*1024+512,py=ty*1024+512,distance+=metres,travel_count++))
    stream
    locate
    mode=view
    mob_start
    notice="Arrived in $cost min"
    log_event 12 "$route"
}

actors() {
    local i x y from elapsed
    local -a signs=('' w r h)
    for i in "${!origin[@]}"; do
        ((health[i]>0 && i>3 && (nx[i]-gx_player)**2+(ny[i]-gy_player)**2<=225)) || continue
        project_label n "${nx[i]}" "${ny[i]}"
    done
    for i in 0 1 2; do
        ((population[i] && health[i+1]>0)) || continue
        ((x=nx[i+1],y=ny[i+1]))
        project_label "${people[i]:0:1}" "$x" "$y"
    done
    for i in 1 2 3 4 5 6; do
        ((beast_hp[i]>0)) && project_label "${signs[beast_kind[i]]}" "${beast_x[i]}" "${beast_y[i]}"
    done
    if ((cargo)); then
        ((from=cargo-1,elapsed=720-(arrival-minutes),
          x=town_x[from]+(town_x[destination]-town_x[from])*elapsed/720,
          y=town_y[from]+(town_y[destination]-town_y[from])*elapsed/720))
        project_label K "$x" "$y"
    fi
    if ((!level && cx==0 && cy==0)); then
        project_label ! "$chapel_x" "$chapel_y"
    fi
    project_label ^ "$home_x" "$home_y"
}

cache_action() {
    local key=$1 id="$gx_player,$gy_player,$cache_kind" stamp n
    case $key in
        w|a) ((cache_kind=(cache_kind+214)%215)) ;;
        s|d) ((cache_kind=(cache_kind+1)%215)) ;;
        x) stamp=$minutes
           for n in "${!carried[@]}"; do
               if [[ ${carried[n]} == "$cache_kind" ]]; then
                   stamp=${freshness[n]:-$minutes}
                   break
               fi
           done
           if take_kind "$cache_kind"; then
               ((stores[$id]++))
               cache_stored["$id,${stores[$id]}"]=$stamp
               notice='Stored'
           else notice='No such item'; fi ;;
        f) if ((stores[$id]>0)); then
               stamp=${cache_stored["$id,${stores[$id]}"]:-$minutes}
               receive "$cache_kind" || return
               if ((cache_kind==1 || cache_kind>=5 && cache_kind<65)); then
                   freshness[selected]=$stamp
               fi
               unset "cache_stored[$id,${stores[$id]}]"
               ((stores[$id]--))
               notice='Retrieved'
           else notice='Empty'; fi ;;
    esac
}
