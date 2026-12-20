direction() {
    (( dx=sine[angle], dy=-sine[(angle+9)%36] ))
    return 0
}

clear_at() {
    local x y
    for x in $((($1-radius)>>10)) $((($1+radius)>>10)); do
        for y in $((($2-radius)>>10)) $((($2+radius)>>10)); do
            if ((campaign && !boat && !level && month!=12 && month!=1 && month!=2)) && river_at "$x" "$y" && ! river_at "$((px>>10))" "$((py>>10))"; then return 1; fi
            [[ ${cells[((y%96+96)%96)*96+(x%96+96)%96]} == [BCMDLT] ]] && return 1
        done
    done
    return 0
}

door() {
    [[ $door_key ]] || return 0
    local k=$door_key
    if [[ ${cells[k]} == D ]]; then
        cells[k]=o
    else
        cells[k]=D
        if ! clear_at "$px" "$py"; then cells[k]=o; return; fi
    fi
    record_door "$door_x" "$door_y" "${cells[k]}"
}

action() {
    local key=${1,,} mx=0 my=0
    dirty=1
    notice=
    case $key in
        0) running=0; return ;;
        p) ((paused=1-paused)); return ;;
        h) ((debug=1-debug)); resize=1; return ;;
    esac
    ((paused && !watching)) && return
    if [[ $key == i || $key == 1 ]]; then
        if [[ $mode == bag ]]; then mode=view; else mode=bag; fi
        return 0
    fi
    if [[ $mode == bag ]]; then bag_input "$key"; return; fi
    case $key in
        q) ((angle=(angle+27)%36)) ;;
        e) ((angle=(angle+9)%36)) ;;
        w|8) angle=0 my=-1024 ;;
        s|2) angle=18 my=1024 ;;
        a|4) angle=27 mx=-1024 ;;
        d|6) angle=9 mx=1024 ;;
        x) ((eye=eye==1741 ? 1050 : 1741)) ;;
        j|' ') if ((campaign && (hurts[4]+hurts[5]>=25 || stamina<8))); then notice='Cannot vault'
               elif [[ $mode == view ]]; then direction; vault; fi ;;
        f|5) [[ $mode == view ]] && interact ;;
        m|3) if [[ $mode == map ]]; then mode=view; else mode=map; fi ;;
    esac
    if ((mx || my)); then
        if clear_at "$((px+mx))" "$((py+my))"; then
            ((px+=mx,py+=my))
        else notice='Blocked. F door / J vault'; fi
        if ((px>>15!=cx || py>>15!=cy)); then stream; fi
    fi
    return 0
}

# Termux reports a tap as a press followed by a release. Turn only once.
decode_tap() {
    local col row event= byte i
    if [[ $1 == '<' ]]; then
        for ((i=0;i<24;i++)); do
            IFS= read -rsN1 -t 0.1 byte || return
            case $byte in
                M) break ;;
                m) return ;;
                *) event+=$byte ;;
            esac
        done
        [[ $byte == M && $event =~ ^0\;([0-9]{1,5})\;([0-9]{1,5})$ ]] || return
        col=$((10#${BASH_REMATCH[1]}))
        row=$((10#${BASH_REMATCH[2]}))
    else
        # Legacy X10 encoding, byte coordinates offset by 32.
        IFS= read -rsN3 -t 0.1 event || return
        [[ ${event:0:1} == ' ' ]] || return
        printf -v col '%d' "'${event:1:1}"
        printf -v row '%d' "'${event:2:1}"
        ((col-=32,row-=32))
    fi
    [[ $mode == view ]] || return
    (( !paused && width>=32 && height>=8 && col>=1 && col<=width &&
       row>=3 && row<=height+2 )) || return
    local u=$((col-1-${#padding}-2*half)) v=$((row-3-height/2))
    if ((u==0 && v==0)); then key=f
    elif ((u*u>4*v*v)); then
        if ((u>0)); then key=d; else key=a; fi
    elif ((v>0)); then key=s; else key=w; fi
}

decode_key() {
    local prefix code
    if [[ $key == $'\e' ]]; then
        key=
        IFS= read -rsn1 -t 0.05 prefix || return
        [[ $prefix == '[' || $prefix == O ]] || return
        IFS= read -rsn1 -t 0.05 code || return
        case $code in
            A) key=w ;;
            B) key=s ;;
            C) key=d ;;
            D) key=a ;;
            '<'|M) [[ $prefix == '[' ]] && decode_tap "$code" ;;
        esac
    else
        key=${key,,}
    fi
}

restore_screen() {
    if [[ $tty_state ]]; then stty "$tty_state"; fi
    printf '\033[?1000l\033[?1006l\033[?25h\033[?1049l'
}

# Current tile first, then the single tile in front.
find_item() {
    local x=$((px>>10)) y=$((py>>10)) k
    door_key= target=${loot_at[$x,$y]}
    [[ $target ]] && return 0
    direction
    ((x+=dx/1024,y+=dy/1024,k=((y%96+96)%96)*96+(x%96+96)%96))
    if [[ ${cells[k]} == [Do] ]]; then
        door_key=$k door_x=$x door_y=$y
    elif [[ ! ${cells[k]} ]]; then target=${loot_at[$x,$y]}; fi
    [[ $target ]]
}

interact() {
    local id kind
    if ! find_item; then door; return; fi
    id=${loot_x[target]},${loot_y[target]}
    kind=${loot_type[target]}
    if ! find_space "$kind" 0 && ! find_space "$kind" 1; then notice="Bag full"; return; fi
    if [[ $loot_save ]] && ! printf '%s %s\n' "$id" "$kind" >> "$loot_save"; then
        notice='Cannot save. Item left in place'
        return
    fi
    add_to_bag "$id" "$kind"
    unset 'loot_at[$id]' 'loot_x[target]' 'loot_y[target]' 'loot_type[target]'
    notice="Taken: ${item_name[kind]}  [I] Bag"
}

bag_input() {
    local key=$1 n=$selected op id i pos=0
    local -a ids=("${!carried[@]}")
    ((bag_count)) || return 0
    case $key in
        a|w|s|d)
            for i in "${!ids[@]}"; do [[ ${ids[i]} == "$n" ]] && pos=$i; done
            if [[ $key == a || $key == w ]]; then ((pos+=bag_count-1)); else ((pos++)); fi
            selected=${ids[pos%bag_count]}
            return ;;
        r) op=ROT ;;
        e) op=BELT ;;
        x)
            op=DROP id="$((px>>10)),$((py>>10))"
            if [[ ${loot_at[$id]} ]]; then notice='Floor occupied'; return; fi ;;
        *) return ;;
    esac
    if ! bag_event "$op" "$n" "$id"; then notice='No space / belt busy'; return; fi
    if [[ $loot_save ]] && ! printf '%s %s %s\n' "$op" "$n" "$id" >> "$loot_save"; then
        street
        notice='Cannot save'
        return
    fi
    [[ $op == DROP ]] && refresh_ground
    return 0
}

# Vault one adjacent low obstacle along its normal. Never cross a second
# obstacle or land inside a doorway, even at a chunk boundary.
vault() {
    local x=$((px>>10)) y=$((py>>10)) vx=0 vy=0 k
    if ((eye<1280)); then notice='Stand up first (X)'; return; fi
    if ((dx*dx>dy*dy)); then ((vx=dx>0?1:-1)); else ((vy=dy>0?1:-1)); fi
    ((x+=vx,y+=vy,k=((y%96+96)%96)*96+(x%96+96)%96))
    if ((campaign)) && river_at "$x" "$y"; then notice="River ahead"; return; fi
    if [[ ${cells[k]} != L ]]; then notice='Face a low barrier'; return; fi
    ((x+=vx,y+=vy,k=((y%96+96)%96)*96+(x%96+96)%96))
    if ((campaign)) && river_at "$x" "$y"; then notice="River ahead"; return; fi
    if [[ ${cells[k]} ]]; then notice='Landing blocked'; return; fi
    ((px=x*1024+512,py=y*1024+512))
    if ((px>>15!=cx || py>>15!=cy)); then stream; fi
    notice='Vaulted'
}
