# Deterministic woodland. Keep town lots and roads clear, including
# negative-coordinate chunks and the anchor for each fast-travel route.
woodland() {
    local i x y
    for ((i=0;i<62;i++)); do
        roll 29; x=$((value+2))
        roll 29; y=$((value+2))
        ((x>=14 && x<=17 || y>=14 && y<=17 || x>=5 && x<=9)) && continue
        tile[y*32+x]=T
    done
}

# One north/south channel per eight chunks, with bridges every 16 m.
river_at() {
    local x=$(($1&255)) y=$(($2&15))
    ((x>=38 && x<41 && y>=2 && y<=13))
}

encounter_start() {
    focus=0
    rand_below 3
    enemy=$((roll_value+1))
    ((foe_hp=12+enemy*5))
    mode=encounter
    log_event 15 "$enemy"
}

foes=(None Wolf Raider Pack)
encounter_action() {
    local key=$1 hurt damage
    case $key in
        5) if ((!magazine || wear>=100)); then notice='Empty or broken'; return; fi
           ((magazine--,wear+=2+arm,foe_hp-=impact[arm])) ;;
        1)
            rand_below 6
            ((damage=4+roll_value+9*(bag[4]>0)+skill/5-2*(hurts[2]+hurts[3]>0)))
            ((foe_hp-=damage))
            notice="Hit for $damage" ;;
        2)
            rand_below 10
            if ((roll_value<7-2*(hurts[4]+hurts[5]>0))); then
                if ((focus)); then beast_hp[focus]=0; focus=0; fi
                enemy=0 mode=view notice='Escaped'
                advance 12
                return
            fi ;;
        3)
            if ! take_kind 1; then notice='Need a ration'; return; fi
            if ((focus)); then beast_hp[focus]=0; focus=0; fi
                enemy=0 mode=view notice='Left food and withdrew'
            advance 5
            return ;;
        4)
            if ! take_kind 2; then notice='Need bandage'; return; fi
            bleeding=0; ((hp+=24,hp=hp>100?100:hp)) ;;
        *) return ;;
    esac
    ((focus)) && beast_hp[focus]=$foe_hp
    if ((foe_hp<=0)); then
        ((kills++,metal+=enemy==2,cloth++,coins+=enemy*3))
        if ((focus)); then beast_hp[focus]=0; focus=0; fi
                enemy=0 mode=view notice='Survived. Found supplies'
        log_event 16 "$kills"
    else
        rand_below 6
        ((hurt=5+enemy*2-coat*2))
        wound "$hurt" "$roll_value"
    fi
    advance 3
}

# A settlement can finish the regional radio link only after all three
# communities have received mail. The world remains playable afterwards.
council() {
    if ((!at_home || !settlers)); then notice='Meet settlers at home'; return; fi
    case $1 in
        1) if ((coins<8)); then notice='Need 8 coins'; return; fi
           ((coins-=8,settlers+=2))
           notice='Two new settlers' ;;
        2) if ((wood<2 || !bag[1])); then notice='Need wood2 + ration'; return; fi
           take_kind 1
           ((wood-=2,trust++,settlers++))
           notice='Community meal' ;;
        3) if ((!power || settlers<4 || !faction[0] || !faction[1] || !faction[2] || radio)); then
               notice='Need power, 4 ppl, all towns'
               return
           fi
           radio=1
           ((trust+=5))
           log_event 17 "$generation"
           notice='Radio online. Region united!'
           ;;
        5) if ((!well || !bag[1] || !wood || garden>=3)); then notice='Need well food wood / max3'; return; fi
           take_kind 1
           ((wood--,garden++))
           notice='Harvest at home cache' ;;
        6) if ((!radio || metal<6 || rail)); then notice='Need radio + metal6'; return; fi
           ((metal-=6,rail=1)); notice='Rail restored. Fare 3' ;;
        4) if ((!radio || metal<3)); then notice='Radio + metal3 needed'; return; fi
           ((metal-=3,stock[1]+=5,stock[6]+=5,stock[11]+=5))
           notice='Food relief dispatched' ;;
        *) return ;;
    esac
    advance 60
}

# Stack floors in disjoint save-coordinate bands, keeping the ring aligned.
# Exterior door cells become solid on upper floors. The roof has parapets.
stairs() {
    local delta=$1 old_px=$px old_level=$level
    room_at_camera
    if ((!inside)); then notice='Enter a building first'; return; fi
    if ((level+delta< -1 || level+delta>2)); then notice='End of stairs'; return; fi
    ((level+=delta,px+=delta*98304*1024))
    reload_area
    if ! clear_at "$px" "$py"; then
        px=$old_px level=$old_level
        reload_area
        notice='Stairs blocked. Move a step'
        return
    fi
    notice="Floor $level   , down . up"
    advance 5
}
