# Flat row-major chunk. B brick, C concrete, M metal, D door.
building() {
    lots[($2/16)*2+$1/16]=1
    local l=$1 t=$2 r=$3 b=$4 mat=$5 door=$6 x y
    rooms[slot]+=" $l $t $r $b"
    for ((x=l;x<=r;x++)); do
        tile[t*32+x]=$mat
        tile[b*32+x]=$mat
        if (((x-l)%3==2 && x<r)); then
            panes[t*32+x]=1 panes[b*32+x]=1
        fi
    done
    for ((y=t;y<=b;y++)); do
        tile[y*32+l]=$mat
        tile[y*32+r]=$mat
        if (((y-t)%3==2 && y<b && y!=(t+b)/2)); then
            panes[y*32+l]=2 panes[y*32+r]=2
        fi
    done
    if ((campaign && gx==0 && gy==0 && t<16 && l<16)); then
        chapel_x=$((r+1)) chapel_y=$(((t+b)/2))
        for ((y=t;y<=b;y++)); do
            if ((chapel>=4)); then tile[y*32+r]=C
            elif (((y-t)%2)); then tile[y*32+r]=B; fi
        done
    fi
    tile[((t+b)/2)*32+door]=D
    # Two rooms off a central corridor
    for ((x=l+1;x<r;x++)); do
        (( x == (l+r)/2 )) && continue
        tile[(t+3)*32+x]=$mat
        tile[(b-3)*32+x]=$mat
    done
}

# Stable per-chunk stream, independent of visit order.
roll() {
    ((state=(1664525*state+1013904223)&4294967295, value=(state>>8)%$1))
}

generate() {
    local gx=$1 gy=$2 slot=$3 i k ox oy quadrant l r t b door mat state value
    local storage_x=$gx
    ((gx-=level*3072))
    rooms[slot]=''
    local -a lots=() tile=() panes=() materials=(B C M)
    ((state=(seed ^ gx*73856093 ^ gy*19349663)&4294967295))
    forest[slot]=0
    if ((campaign && (gx!=0 || gy!=0) && !(gx==3 && gy==0) && !(gx==-3 && gy==-2) &&
         ((gx&7)==1 || ((gx*37+gy*13+seed)&3)==0) )); then
        forest[slot]=1
        woodland
    elif ((gx==0 && gy==0 && seed==19840614)); then
        building 2 3 12 13 C 12
        building 2 16 12 28 B 12
        building 19 2 29 14 B 19
        building 19 17 29 29 M 19
        for ((i=13;i<=17;i++)); do tile[11*32+i]=M; done
        tile[18*32+18]=L tile[18*32+17]=L tile[20*32+13]=L
    else
        # Reserve continuous streets at boundaries and between lots.
        for quadrant in 0 1 2 3; do
            roll 6
            ((value==0 && quadrant>0)) && continue
            roll 3; mat=${materials[value]}
            roll 3; ((l=2+16*(quadrant%2)+value))
            roll 2; ((r=13+16*(quadrant%2)-value))
            roll 2; ((t=2+16*(quadrant/2)+value))
            roll 2; ((b=13+16*(quadrant/2)-value))
            ((door=quadrant%2?l:r))
            building "$l" "$t" "$r" "$b" "$mat" "$door"
        done
    fi
    # A waist-high barrier along one side of the street, leaving a lane.
    if ((gx || gy)); then
        roll 2
        ((i=10*32+14+value*2))
        tile[i]=L tile[i+1]=L
    fi
    gx=$storage_x
    if ((level)); then
        for i in "${!tile[@]}"; do
            if ((level==2)); then
                tile[i]=L
            elif [[ ${tile[i]} == D ]]; then
                tile[i]=C
            fi
        done
        if ((level==-1 || level==2)); then panes=(); fi
    fi
    if ((campaign && level==0)); then
        local change
        for change in "${!mods[@]}"; do
            if [[ $change == "$gx,$gy,"* ]]; then
                i=${change##*,}
                tile[i]=${mods[$change]}
            fi
        done
    fi
    # Each slot owns a disjoint 32x32 patch in a 96x96 ring.
    for i in ${occupied[slot]}; do unset 'cells[i]' 'windows[i]'; done
    occupied[slot]=''
    ((ox=slot%3*32,oy=slot/3*32))
    for i in "${!tile[@]}"; do
        ((k=(oy+i/32)*96+ox+i%32))
        mat=${tile[i]}
        if [[ $mat == D && ${changes[$gx,$gy,$i]} == o ]]; then mat=o; fi
        cells[k]=$mat
        windows[k]=${panes[i]:-0}
        occupied[slot]+="$k "
    done
    stock_chunk "$gx" "$gy" "$slot"
    loaded[slot]=$gx,$gy
}

stream() {
    local gx gy slot
    ((cx=px>>15,cy=py>>15))
    for ((gy=cy-1;gy<=cy+1;gy++)); do
        for ((gx=cx-1;gx<=cx+1;gx++)); do
            ((slot=((gy%3+3)%3)*3+(gx%3+3)%3))
            [[ ${loaded[slot]} == "$gx,$gy" ]] || generate "$gx" "$gy" "$slot"
        done
    done
    refresh_ground
}

declare -A changes
street() {
    local id state
    load_bag
    loot_x=() loot_y=() loot_type=()
    cells=() windows=() loaded=() occupied=() changes=()
    if [[ -f $save ]]; then
        while read -r id state; do
            [[ $id =~ ^-?[0-9]+,-?[0-9]+,[0-9]+$ && $state =~ ^[Do]$ ]] && changes[$id]=$state
        done < "$save"
    fi
    stream
}

record_door() {
    local id="$(( $1>>5 )),$(( $2>>5 )),$(( ($2&31)*32+($1&31) ))"
    changes[$id]=$3
    if [[ $save ]]; then
        printf '%s %s\n' "$id" "$3" >> "$save" || save_error=1
    fi
}

# Stable world positions identify finds even after a ring slot is reused.
declare -A taken loot_at
item_name=(Water Ration Bandage Battery Hammer)
item_icon=(W R A B H)
item_mass=(550 340 60 120 820)

# The pickup log doubles as an event log. Old "x,y kind" records remain valid.
declare -A ground
item_w=(1 2 1 1 1)
item_h=(2 2 1 1 3)

# First fit on a 6x5 grid, with an optional quarter turn.
find_space() {
    local kind=$1 turn=$2 ignore=$3 p x y w h occupied_by
    w=${item_w[kind]} h=${item_h[kind]}
    ((turn)) && { w=${item_h[kind]}; h=${item_w[kind]}; }
    for ((p=0;p<30;p++)); do
        ((p%6+w<=6 && p/6+h<=5)) || continue
        placement=()
        for ((y=0;y<h;y++)); do
            for ((x=0;x<w;x++)); do
                occupied_by=${grid[p+y*6+x]}
                [[ ! $occupied_by || $occupied_by == "$ignore" ]] || continue 3
                placement+=("$((p+y*6+x))")
            done
        done
        return 0
    done
    return 1
}

clear_slot() {
    local i
    for i in "${!grid[@]}"; do
        [[ ${grid[i]} == "$1" ]] && unset 'grid[i]'
    done
    return 0
}

place_slot() {
    local i
    clear_slot "$1"
    for i in "${placement[@]}"; do grid[i]=$1; done
    rotated[$1]=$2
}

add_to_bag() {
    local id=$1 kind=$2 turn=0
    if [[ ${ground[$id]} ]]; then
        unset 'ground[$id]'
    elif [[ ${taken[$id]} ]]; then
        return 0
    else
        taken[$id]=1
    fi
    ((bag[kind]++,bag_count++,grams+=item_mass[kind],++serial))
    carried[serial]=$kind
    if ((campaign && (kind==1 || kind>=5 && kind<65))); then freshness[serial]=$minutes; fi
    selected=$serial
    if ! find_space "$kind" 0; then
        turn=1
        find_space "$kind" 1 || return 0  # legacy overflow remains selectable
    fi
    place_slot "$serial" "$turn"
}

bag_event() {
    local op=$1 n=$2 id=$3 kind i turn
    [[ $n =~ ^[1-9][0-9]{0,8}$ && ${carried[n]} ]] || return 1
    kind=${carried[n]}
    case $op in
        ROT)
            ((n!=belt)) || return 1
            turn=$((1-rotated[n]))
            find_space "$kind" "$turn" "$n" || return 1
            place_slot "$n" "$turn" ;;
        BELT)
            if ((belt==n)); then
                find_space "$kind" 0 || return 1
                place_slot "$n" 0
                belt=0
            elif ((belt==0)); then
                clear_slot "$n"
                belt=$n
            else return 1; fi ;;
        DROP)
            [[ $id =~ ^-?[0-9]+,-?[0-9]+$ && ! ${ground[$id]} ]] || return 1
            ground[$id]=$kind
            clear_slot "$n"
            unset 'carried[n]' 'rotated[n]'
            ((n==belt)) && belt=0
            ((bag[kind]--,bag_count--,grams-=item_mass[kind]))
            selected=0
            for i in "${!carried[@]}"; do selected=$i; break; done ;;
        *) return 1 ;;
    esac
    return 0
}

load_bag() {
    local id kind pos
    taken=() loot_at=() bag=() grams=0 bag_count=0
    grid=() rotated=() carried=() serial=0 selected=0 belt=0 ground=()
    [[ -f $loot_save ]] || return 0
    while read -r id kind pos; do
        if [[ $id =~ ^-?[0-9]+,-?[0-9]+$ && $kind =~ ^[0-4]$ ]]; then
            add_to_bag "$id" "$kind"
        elif [[ $id == ROT || $id == BELT || $id == DROP ]]; then
            bag_event "$id" "$kind" "$pos"
        fi
    done < "$loot_save"
}

# Dropped finds occupy indices above the 45 generated slots.
refresh_ground() {
    local j id x y
    for j in "${!loot_x[@]}"; do
        ((j>=45)) || continue
        id=${loot_x[j]},${loot_y[j]}
        unset 'loot_at[$id]' 'loot_x[j]' 'loot_y[j]' 'loot_type[j]'
    done
    j=45
    for id in "${!ground[@]}"; do
        x=${id%,*} y=${id#*,}
        [[ $x =~ ^-?(0|[1-9][0-9]{0,11})$ && $y =~ ^-?(0|[1-9][0-9]{0,11})$ ]] || continue
        ((x>>5>=cx-1 && x>>5<=cx+1 && y>>5>=cy-1 && y>>5<=cy+1)) || continue
        loot_x[j]=$x loot_y[j]=$y loot_type[j]=${ground[$id]} loot_at[$id]=$j
        ((++j))
    done
}

stock_chunk() {
    local gx=$1 gy=$2 slot=$3 n j x y kind old
    for ((n=0;n<5;n++)); do
        ((j=slot*5+n))
        if [[ ${loot_x[j]} ]]; then
            old=${loot_x[j]},${loot_y[j]}
            unset 'loot_at[$old]'
        fi
        unset 'loot_x[j]'  'loot_y[j]' 'loot_type[j]'
        if ((n==4)); then
            ((gx==0 && gy==0)) || continue
            x=15 y=22 kind=0
        else
            # One find in each occupied lot, in the central corridor.
            [[ ${lots[n]} ]] || continue
            ((x=gx*32+7+16*(n%2), y=gy*32+7+16*(n/2),
              kind=((seed+gx*31+gy*17+n*7)%5+5)%5))
        fi
        if ((n<4 && (gx || gy) && n%2==0)); then
            ((kind=5+((seed+gx*41+gy*13+n*7)%210+210)%210))
        fi
        [[ ${taken[$x,$y]} ]] && continue
        loot_at[$x,$y]=$j
        loot_x[j]=$x loot_y[j]=$y loot_type[j]=$kind
    done
}
