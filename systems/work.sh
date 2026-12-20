# Salvage is exhausted per 4x4 metre area. Forests outside town offer
# renewable forage, while construction materials require a new site.
salvage() {
    local key="$((px>>12)),$((py>>12))" amount=1
    if [[ ${searched[$key]} ]]; then notice='Searched. Move 4 metres'; return; fi
    searched[$key]=1
    ((amount+=bag[4]>0,wood+=amount,stone+=amount))
    if ((inside)); then ((metal+=2,cloth+=2)); else ((metal++,cloth++)); fi
    rand_below 6
    ((roll_value==0)) && ((fuel++))
    notice="Wood+$amount Stone+$amount Metal Cloth"
    wear_tool
    advance "$((20+5*(hurts[2]+hurts[3]>0)))"
}

hunt() {
    if ((town>=0 || inside)); then notice='Leave town to hunt'; return; fi
    rand_below 10
    if ((roll_value<4+2*(bag[4]>0)+coat)); then
        if receive 1; then ((kills++,cloth++)); notice='Game: ration and hide'; fi
    elif ((roll_value==9)); then wound 12 4
    else notice='Lost the trail'; fi
    advance 90
}

# One adjacent tile, grid-aligned. Prevent trapping a survivor on spawn
# and preserve roads into every fast-travel destination.
masonry() {
    local x=$gx_player y=$gy_player k id i
    direction
    if ((dx*dx>dy*dy)); then ((x+=dx>0?1:-1)); else ((y+=dy>0?1:-1)); fi
    ((k=((y%96+96)%96)*96+(x%96+96)%96))
    id="$((x>>5)),$((y>>5)),$(((y&31)*32+(x&31)))"
    if river_at "$x" "$y"; then notice="Water"; return; fi
    if [[ ${mods[$id]} ]]; then
        unset 'mods[$id]' 'integrity[$id]'
        ((stone+=2))
        notice='Wall dismantled'
    else
        if [[ ${cells[k]} || ${loot_at[$x,$y]} ]] || ((x==home_x && y==home_y)); then notice='Tile occupied'; return; fi
        for i in 0 1 2; do
            if ((town_x[i]==x && town_y[i]==y)); then notice='Keep route open'; return; fi
        done
        if ((stone<3 || !bag[4])); then notice='Need 3 stone and hammer'; return; fi
        ((stone-=3,skill++,projects++))
        mods[$id]=C integrity[$id]=100
        notice='Stone wall built'
    fi
    wear_tool
    reload_area
    stability
    advance 40
}

build() {
    local key=$1
    if [[ $key == 1 ]]; then salvage; return; fi
    if [[ $key == 8 ]]; then masonry; return; fi
    if [[ $key == 9 ]]; then
        if river_at "$gx_player" "$gy_player"; then notice="Need dry land"; return; fi
        if ((shelter || well || stove || power || settlers)); then notice='Base already established'; return; fi
        home_x=$gx_player home_y=$gy_player
        at_home=1 notice='Camp moved'
        return
    fi
    ((at_home)) || { notice='Return home with Y 4'; return; }
    case $key in
        2) if ((wood<2 || stone<2 || shelter>=3)); then notice='Need 2 wood+stone or max'; return; fi
           ((wood-=2,stone-=2,shelter++,roof_hp=100))
           stability
           if ((!shelter)); then advance 40; return; fi ;;
        3) if ((!shelter || stove || stone<4)); then notice='Need shelter and 4 stone'; return; fi
           ((stone-=4,stove=1)) ;;
        4) if ((well || wood<2 || metal<2)); then notice='Need 2 wood and metal'; return; fi
           ((wood-=2,metal-=2,well=1)) ;;
        5) if ((power || metal<4 || !shelter || !bag[3])); then notice='Shelter +4 metal +battery'; return; fi
           take_kind 3
           ((power=1,metal-=4)) ;;
        6) if ((shelter<2 || !well || !stove || !trust || settlers)); then notice='Need roof2 stove well trust'; return; fi
           settlers=2 founded=1
           log_event 13 "$generation" ;;
        7) if ((!well)); then notice='Build a well'; return; fi
           receive 0 || return
           notice='Filled bottle'
           advance 5
           return ;;
        *) return ;;
    esac
    ((skill++,projects++))
    notice='Built'
    log_event 14 "$key"
    advance "$((skill>=4?40:60))"
}

craft() {
    case $1 in
        1) if ((cloth<2)); then notice='Need 2 cloth'; return; fi
           receive 2 || return
           ((cloth-=2)) ;;
        2) if ((wood<1 || metal<2)); then notice='Need wood + 2 metal'; return; fi
           receive 4 || return
           ((wood--,metal-=2)) ;;
        3) if ((coat || cloth<4)); then notice='Need 4 cloth or equipped'; return; fi
           ((cloth-=4,coat=1)) ;;
        4) if ((mask || cloth<2 || metal<1)); then notice='Need cloth2 metal1 or worn'; return; fi
           ((cloth-=2,metal--,mask=1)) ;;
        5) if ((metal<4 || !bag[4] || bike>=12)); then notice='4 metal + hammer / max'; return; fi
           ((metal-=4,bike=12)) ;;
        6) if ((metal<8 || !bag[4] || !bag[3] || truck>0)); then notice='8 metal hammer battery / max'; return; fi
           take_kind 3
           ((metal-=8,truck=1))
           components=(100 100 100 100 100) ;;
        7) if ((!stove || !at_home || wood<1)); then notice='Home stove + wood'; return; fi
           if ! take_kind 1; then notice="Need ration"; return; fi
           ((wood--,food+=55,food=food>100?100:food,cold=0)) ;;
        9) if ((wood<5 || metal<1 || boat)); then notice='Need wood5 metal1 or built'; return; fi
           ((wood-=5,metal--,boat=1)) ;;
        8) if ((!power || !at_home)); then notice='Need home power'; return; fi
           charge=180 ;;
        *) return ;;
    esac
    ((skill++))
    notice='Work complete'
    advance 30
}

# Optional public project. Each stage has its own cost, time and effect.
# This is a game recipe, not a reconstruction procedure.
restore_chapel() {
    if ((town!=0 || level)); then notice='Work crew meets in Novaya'; return; fi
    if ((!bag[4])); then notice='Bring hammer'; return; fi
    case $chapel in
        0) ((stone>=3)) || { notice='Need 3 stone'; return; }
           ((stone-=3)) ;;
        1) ((stone>=2 && bag[0])) || { notice='Need 2 stone + water'; return; }
           ((stone-=2)); take_kind 0 ;;
        2) ((wood>=3)) || { notice='Need 3 wood'; return; }
           ((wood-=3)) ;;
        3) ((stone>=5)) || { notice='Need 5 stone'; return; }
           ((stone-=5)) ;;
        4) ((wood>=2 && metal>=2)) || { notice='Need wood2 + metal2'; return; }
           ((wood-=2,metal-=2,trust+=3,population[0]+=5)) ;;
        *) notice='Chapel already restored'; return ;;
    esac
    ((chapel++,skill++,projects++,coins+=5))
    log_event 18 "$chapel"
    reload_area
    notice="Chapel $chapel/5 +5 coins"
    wear_tool
    advance 90
}

wear_tool() {
    ((bag[4])) || return 0
    ((++tool_wear))
    if ((tool_wear>=20)); then
        take_kind 4
        tool_wear=0
        ((metal++))
        notice='Hammer broke. Recovered metal'
    fi
}
