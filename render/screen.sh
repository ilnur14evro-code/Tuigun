layout() {
    (( width=cols>120?120:cols, info=4,
       height=rows-info, height=height>40?40:height ))
    ((half=(width-1)/4,half=half>15?15:half))
    printf -v padding '%*s' "$(((width-4*half-1)/2))" ''
    resize=0
    wipe=$'\e[2J'
    previous=()
    cached_view=

    printf -v blank '%*s' "$width" ""
}

line() {
    local s
    printf -v s '%-*.*s' "$width" "$width" "$1"
    next+=("$s")
}

show_bag() {
    local y x n s kind marker title='Empty' belt_name='-' size='-' in_grid=0
    if ((belt)); then belt_name=${item_name[carried[belt]]}; fi
    if ((selected)); then
        kind=${carried[selected]}
        title=${item_name[kind]}
        size="${item_w[kind]}x${item_h[kind]}"
        if ((rotated[selected])); then size="${item_h[kind]}x${item_w[kind]}"; fi
        ((selected==belt)) && size=BELT
    fi
    line "BAG  $bag_count items  $grams g"
    for ((y=0;y<5;y++)); do
        s=
        for ((x=0;x<6;x++)); do
            n=${grid[y*6+x]}
            if [[ ! $n ]]; then s+=' . '; continue; fi
            marker=${item_icon[carried[n]]}
            if ((n==selected)); then s+="[$marker]"; in_grid=1; else s+=" $marker "; fi
        done
        line "$s  ${item_icon[y]} ${item_name[y]} x${bag[y]:-0}"
    done
    ((selected && selected!=belt && !in_grid)) && size=OVERFLOW
    line "Selected: $title $size"
    line "Belt: $belt_name  E:belt  X:drop"
    if ((height>=9)); then line "I:close  R:rotate  Arrows:select"; fi
    while ((${#next[@]}<=height)); do line ''; done
}

compose() {
    local header state msg i pos face data
    local dirs=(N E S W)
    face=${dirs[angle/9]}
    next=()
    if ((width<32 || height<8)); then
        line "Zoom out: need 32x12"
    else
        line ''
        local display_mode=$mode
        ((watching)) && display_mode=view
        case $display_mode in
            view)
                if ((reuse_view)); then next+=("${cached_rows[@]}")
                else
                    scene
                    if ((watching && !campaign)); then cached_rows=("${next[@]:1}"); fi
                fi ;;
            bag) show_bag ;;
            map) panel 'TUIGUN  /  REGION      N ^' ' Most ----+       -81,-39' '          |' '       Novaya -------- Rudnik' '       15,25           111,25' "You $((gx_player-level*98304)),$gy_player Z$level" "Home $home_x,$home_y" 'M Close    Y Travel' ;;
            *) show_panel ;;
        esac
        if ((watching)); then
            if ((pending)) || [[ ! $signature ]]; then brain_observe; fi
            state=AI
            ((paused)) && state=PAUSE
            header="TUIGUN $state #$learned ${last_key^^} $feedback"
            data="BG:${#helper_pid[@]} XP:$shared_steps SYNC:$sync_rounds"
            ((${#data}>width)) && data="B${#helper_pid[@]} X$shared_steps S$sync_rounds"
            msg="H$hp W$water F$food C$coins D$day x$((speed+1))"
            ((memory_error)) && msg='MEMORY SAVE FAILED'
            line "$msg"
            line 'P Pause  N Step  0 Save & quit'
        else
            state=Wilds
            ((town>=0)) && state=${town_name[town]}
            ((hazard)) && state=RAD
            ((paused)) && state=PAUSE
            header="TUIGUN D$((day+1)) $clock_text $state Z$level $face"
            data="HP$hp W$water F$food E$energy"
            ((lamp)) && data+=" L$charge"
            ((eye<1280)) && data+=' LOW'
            msg=$notice
            if ((bleeding || oxygen<50 || infection>=45 || poison>=40 || warmth<22 || warmth>75)); then
                msg="Bleed$bleeding Air$oxygen Inf$infection Tox$poison T$warmth"
            fi
            if ((disk_error)); then msg='SAVE FAILED'
            elif ((paused)); then msg='P Resume   0 Save and quit'
            elif [[ ! $msg && $mode == view ]]; then
                if find_item; then msg="F Take ${item_name[loot_type[target]]}"
                elif [[ $door_key ]]; then msg='F Toggle door'
                else msg="X$((gx_player-level*98304)) Y$gy_player  ${sky_names[weather]} ${temp}C"; fi
            fi
            ((debug)) && msg="Map ${ray_us}us UI ${buffer_us}us"
            line "$msg"
            case $mode in
                view) line '? Help  V Systems  F Use  I Bag' ;;
                bag) line 'U Use R Turn X Drop E Belt I End' ;;
                map) line 'M Close  Y Routes  0 Save & exit' ;;
                death|encounter) line 'Choose number   0 Save & exit' ;;
                *) line 'Space Back     0 Save & exit' ;;
            esac
        fi
        printf -v header '%-*.*s' "$width" "$width" "$header"
        printf -v data '%-*.*s' "$width" "$width" "$data"
        next=("$header" "$data" "${next[@]:1}")
    fi
    frame=$wipe
    wipe=
    for i in "${!next[@]}"; do
        [[ ${next[i]} == "${previous[i]}" ]] && continue
        printf -v pos '\e[%d;1H' "$((i+1))"
        frame+=$pos${next[i]}
    done
    previous=("${next[@]}")
}
