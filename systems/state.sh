# Player campaigns own their state. The old door and pickup logs are
# imported once, then kept intact for players returning to 0.5.
declare -A mods searched stores cache_stored
town_name=(Novaya Rudnik Most)
town_x=(15 111 -81)
town_y=(25 25 -39)
people=(Vera Ilya Oleg)
jobs=(Medic Mason Mechanic)
parts=(Head Chest LeftArm RightArm LeftLeg RightLeg)
products=(Water Ration Bandage Battery Hammer)
sky_names=(Clear Cloud Rain Fog Snow)
month_days=(0 31 28 31 30 31 30 31 31 30 31 30 31)
state_fields=(px py angle pitch eye minutes food water energy hp wet dose cold
 lamp charge wood stone cloth metal fuel coins coat mask bike truck skill
 trust generation start_day distance home_x home_y shelter stove well power
 settlers projects serial selected belt cargo destination arrival events
 chapel quests contract enemy foe_hp radio level injury_count travel_count kills next_risk death_x death_y founded
 rng death_level tool_wear garden boat rail stress morale)
index_fields=(carried rotated grid stock population treasury hurts log_day log_code
 log_num faction)
map_fields=(taken ground changes mods searched stores cache_stored)

rand_below() {
    ((rng=(rng*1664525+1013904223)&4294967295, roll_value=(rng>>8)%$1))
    return 0
}

log_event() {
    local slot=$((events%24))
    log_code[slot]=$1 log_day[slot]=$((minutes/1440)) log_num[slot]=${2:-0}
    ((++events))
}

# Two alternating snapshots. Only allowlisted variables and numbers or
# single tile identifiers can be restored. Save files are never executed.
snapshot() {
    local name i
    printf 'TGN3 %s %s\n' "$seed" "$revision" || return 1
    for name in "${state_fields[@]}"; do printf 'V %s %s\n' "$name" "${!name}" || return 1; done
    for name in "${index_fields[@]}" "${map_fields[@]}"; do
        local -n table=$name
        for i in "${!table[@]}"; do printf 'A %s %s %s\n' "$name" "$i" "${table[$i]}" || return 1; done
    done
    printf 'END %s\n' "$revision"
}

save_world() {
    ((campaign)) && [[ $world_file ]] || return 0
    local next_slot=$((1-world_slot))
    ((++revision))
    local path="$world_file.$next_slot" tmp
    tmp=$path
    if command -v mv >/dev/null; then tmp=$path.tmp.$$; fi
    if snapshot > "$tmp" && { [[ $path == "$tmp" ]] || mv -f -- "$tmp" "$path"; }; then
        world_slot=$next_slot unsaved=0 disk_error=0
    else
        disk_error=1
        return 1
    fi
}

read_world() {
    local slot=$1 i t name key value extra version count=0
    local -a records
    [[ -f $world_file.$slot ]] || return 1
    mapfile -t records < "$world_file.$slot" || return 1
    [[ ${records[0]} =~ ^TGN[123]\ $seed\ ([1-9][0-9]{0,11})$ ]] || return 1
    version=${BASH_REMATCH[1]}
    ((version>revision)) && [[ ${records[-1]} == "END $version" ]] || return 1
    local num='^-?(0|[1-9][0-9]{0,12})$'
    for ((i=1;i<${#records[@]}-1;i++)); do
        read -r t name key value extra <<< "${records[i]}"
        [[ ! $extra && $name =~ ^[a-z_]+$ ]] || return 1
        case $t in
            V) [[ $name == "${state_fields[count]}" && $key =~ $num && ! $value ]] || return 1
               ((++count)) ;;
            A) if [[ " ${index_fields[*]} " == *" $name "* ]]; then
                   [[ $key =~ ^(0|[1-9][0-9]{0,8})$ && $value =~ $num ]] || return 1
               elif [[ " ${map_fields[*]} " == *" $name "* ]]; then
                   [[ $key =~ ^-?[0-9]+,-?[0-9]+(,-?[0-9]+){0,2}$ ]] || return 1
                   [[ $value =~ $num || $value =~ ^[oDBCLM]$ ]] || return 1
               else return 1; fi ;;
            *) return 1 ;;
        esac
    done
    if [[ ${records[0]} == TGN1* ]]; then
        ((count==base_fields)) || return 1
        serial_person=0 braces=3 roof_hp=100 components=()
    elif [[ ${records[0]} == TGN2* ]]; then ((count==v2_fields)) || return 1
    else ((count==${#state_fields[@]})) || return 1; fi
    for name in "${index_fields[@]}" "${map_fields[@]}"; do
        local -n clear_table=$name
        clear_table=()
    done
    for ((i=1;i<${#records[@]}-1;i++)); do
        read -r t name key value <<< "${records[i]}"
        if [[ $t == V ]]; then printf -v "$name" '%s' "$key"
        else
            local -n dest_table=$name
            dest_table[$key]=$value
        fi
    done
    revision=$version world_slot=$slot
    return 0
}

reload_area() {
    loaded=() occupied=() cells=() windows=() loot_at=() loot_x=() loot_y=() loot_type=()
    stream
}

campaign_start() {
    local i n kind
    survival_init
    campaign=1 revision=0 world_slot=1 disk_error=0 unsaved=0
    world_file=$HOME/.tuigun-$seed.world
    ((watching)) && world_file=
    # Hold a kernel file lock for the entire manual campaign. It is released
    # automatically when the game exits, including crashes or SIGKILL.
    if [[ $world_file && ${world_lock_file:-} != "$world_file.lock" ]]; then
        # Legacy shell-only tests remove PATH deliberately. Resolve the trusted
        # system flock binary without weakening exclusive campaign locking.
        local flock_cmd
        if command -v flock >/dev/null; then flock_cmd=$(command -v flock)
        elif [[ -x /usr/bin/flock ]]; then flock_cmd=/usr/bin/flock
        elif [[ -x ${PREFIX:-/nonexistent}/bin/flock ]]; then flock_cmd=$PREFIX/bin/flock
        else echo 'Missing flock (Termux: pkg install util-linux)' >&2; return 1
        fi
        if [[ ${world_lock_fd:-} ]]; then
            "$flock_cmd" -u "$world_lock_fd"
            exec {world_lock_fd}>&-
            unset world_lock_fd
        fi
        exec {world_lock_fd}>"$world_file.lock" || return 1
        if ! "$flock_cmd" -n "$world_lock_fd"; then
            echo "Another manual campaign already uses WORLD_SEED=$seed" >&2
            exec {world_lock_fd}>&-
            unset world_lock_fd
            return 1
        fi
        world_lock_file=$world_file.lock
    fi
    serial_person=0 births=0 losses=0 moves=0 focus=0 dynasty=0
    rounds=12 magazine=6 arm=0 wear=0 braces=3 roof_hp=100 integrity=()
    local field
    for field in "${index_fields[@]:10}"; do
        local -n reset_array=$field
        reset_array=()
    done
    components=(100 100 100 100 100)
    save= loot_save=
    minutes=480 rng=$seed generation=1 start_day=0 distance=0
    hp=100 food=86 water=80 energy=95 wet=0 dose=0 cold=0
    lamp=0 charge=90 wood=0 stone=0 cloth=1 metal=0 fuel=0 coins=24
    coat=0 mask=0 bike=0 truck=0 skill=0 trust=0
    home_x=15 home_y=25 shelter=0 stove=0 well=0 power=0 settlers=0 projects=0
    cargo=0 destination=0 arrival=0 events=0 chapel=0 quests=0 contract=0 enemy=0 foe_hp=0 radio=0 level=0 injury_count=0
    travel_count=0 kills=0 next_risk=540 death_x=0 death_y=0 founded=0 death_level=0 tool_wear=0 garden=0 boat=0 rail=0 stress=0 morale=65
    population=(47 31 53) treasury=(80 75 110) faction=(0 0 0)
    stock=() hurts=() log_day=() log_code=() log_num=()
    mods=() stores=() searched=() cache_stored=()
    for ((i=0;i<15;i++)); do rand_below 8; stock[i]=$((roll_value+2)); done
    log_event 0 1984
    for ((i=0;i<3;i++)); do
        rand_below 4
        log_event "$((i+1))" "$((1985+i*4+roll_value))"
    done
    log_event 4 1
    if [[ $world_file ]]; then
        read_world 0 || :
        read_world 1 || :
    fi
    if [[ $world_file ]] && ((!revision)) && [[ -e $world_file.0 || -e $world_file.1 ]]; then
        campaign=0
        echo 'No complete campaign snapshot. Choose another WORLD_SEED.' >&2
        return 1
    fi
    bag_count=0 grams=0 bag=()
    for kind in "${carried[@]}"; do ((bag_count++,bag[kind]++,grams+=item_mass[kind])); done
    reload_area
    calendar
    locate
    life_start
    [[ ${beast_kind[1]} ]] || mob_start
    [[ ${components[0]} ]] || components=(100 100 100 100 100)
    for field in "${!mods[@]}"; do : "${integrity[$field]:=100}"; done
    mode=view
    ((enemy)) && mode=encounter
    ((hp<=0)) && mode=death
    notice='Arrows Move   ? Field guide'
    return 0
}

remove_item() {
    local n=$1 k i
    [[ ${carried[n]} ]] || return 1
    k=${carried[n]}
    unset 'freshness[n]'
    clear_slot "$n"
    unset 'carried[n]' 'rotated[n]'
    ((belt==n)) && belt=0
    ((bag[k]--,bag_count--,grams-=item_mass[k]))
    selected=0
    for i in "${!carried[@]}"; do selected=$i; break; done
    return 0
}

take_kind() {
    local i
    for i in "${!carried[@]}"; do
        if [[ ${carried[i]} == "$1" ]]; then remove_item "$i"; return; fi
    done
    return 1
}

receive() {
    local kind=$1
    if ! find_space "$kind" 0 && ! find_space "$kind" 1; then notice='Bag full'; return 1; fi
    # Synthetic items have no source cell.
    local gift="gift$serial"
    add_to_bag "$gift" "$kind"
    unset 'taken[$gift]'
    return 0
}
