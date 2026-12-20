# At most eight essential rows so menus also work at 32x10.
panel() {
    local row
    for row in "$@"; do
        ((${#next[@]}>height)) && break
        line "$row"
    done
    while ((${#next[@]}<=height)); do line ''; done
}

show_panel() {
    local i k s name n info mark
    case $mode in
        civic) civic_panel ;;
        succession) panel 'PASS THE CAMP ON?' 'Advance 20 years and retire.' 'Items go to local cache.' 'Requires village, well, roof.' 'Y Confirm   Space Cancel' ;;
        field) field_panel ;;
        garage) panel "WORKSHOP  Truck $truck Fuel $fuel" "Engine ${components[0]} Wheels ${components[1]}" "Battery ${components[2]} Clutch ${components[3]}" "Brakes ${components[4]}" "< ${component_name[component]} >" 'F Repair 45%: M2 + hammer' '0% stops truck travel' ;;
        structure) panel "HOME Roof $shelter HP $roof_hp" "Braces $braces  Stone $stone" "Wood $wood  Snow adds load" '1 Add brace W2' '2 Remove brace: risk collapse' '3 Maintain roof W1' ;;
        exchange) panel "SUPPLIES $((supply-4))/210" "${item_name[supply]}  ${item_mass[supply]}g" "Price $((item_mass[supply]/200+3))  Coins $coins" "Bag ${bag[supply]:-0}" 'Up/down type Left/right size' 'F Buy  X Sell  I then U use' ;;
        encounter) panel "ENCOUNTER: ${foes[enemy]}" "HP $hp   Threat $foe_hp" "Hammer ${bag[4]:-0} Armor $coat" '1 Fight  2 Retreat' '3 Distract with ration' '4 Bandage   5 Shoot' '0 Save encounter and leave' ;;
        council) panel "COUNCIL  Ppl $settlers  Radio $radio" "Trust $trust Farm $garden Rail $rail" "Mail ${faction[0]} / ${faction[1]} / ${faction[2]}" '1 Recruit two: 8 coins' '2 Meal: wood2 + food1' '3 Radio: power, 4 settlers,' '  deliver to all three towns' '4 Aid  5 Farm  6 Rail' ;;
        restoration)
            local stages=('Foundation: stone 3' 'Mortar: stone 2 + water' 'Centring: wood 3' 'Arch: stone 5' 'Roof: wood 2 + metal 2' 'Open to residents')
            panel 'NOVAYA / CHAPEL / 1886' "Restored $chapel of 5" "${stages[chapel]}" "Stone $stone Wood $wood Metal $metal" 'Hammer required' 'F Work 90 min / +5 coins' 'Finish: trust +3, people +5' 'Space: back' ;;
        guide) case $guide_page in
            0) panel 'TUIGUN   Field notes' 'C Body    I Bag     U Belt' 'F Pick up / open   L Light' 'B Camp    K Craft   Z Search' 'G Market  Y Routes  M Map' 'T Rest    O Cache   N Journal' 'Z gather > B2 roof > B4 well' 'Arrows: next page  1/4' ;;
            1) panel 'CAMP AND RESTORATION' 'Z Search a new 4x4 area' 'B 2 Roof, 3 stove, 4 well' 'K 2 Hammer, B R chapel' 'G J Mail, Y 2 to Rudnik' 'B 6 Found, / Council' 'Radio needs mail to 3 towns' 'Arrows: next page  2/4' ;;
            2) panel 'CONTROLS' 'Arrows walk   Q E face' 'X Crouch  J Vault  R Wait' ', Downstairs  . Upstairs' 'I then U use or E belt' 'G trader hours 07-21' '0 Save & exit  P Pause' 'Arrows: next page  3/4' ;;
            3) panel "MAP KEY" "@ You   ^ Camp   * Cache" "# % X Walls  = Window" "+ Door  / Open  - Vault" "W Water R Food H Hammer" "A Med B Battery ! Chapel" "& Tree   ~ River   _ Ice" 'V Systems  ! Shoot   4/4' ;;
            esac ;;
        body) body_panel ;;
        details) panel "$date_text $clock_text ${sky_names[weather]} ${temp}C" \
             "HP $hp Food $food H2O $water" "Energy $energy Cold $cold Wet $wet" \
             "Rad $dose Zone $hazard Cover $covered" "Head ${hurts[0]:-0} Chest ${hurts[1]:-0} damage" \
             "Arms ${hurts[2]:-0}/${hurts[3]:-0} Legs ${hurts[4]:-0}/${hurts[5]:-0}" \
             "Coat$coat Mask$mask Stress$stress Mood$morale" "Skill $skill Trust $trust Gen $generation" ;;
        camp) panel "CAMP $home_x,$home_y Near:$at_home" "Wood $wood Stone $stone Metal $metal" \
             "1 Search  2 Roof $shelter/3 W2 S2" "3 Stove $stove S4  4 Well $well W2 M2" \
             "5 Power $power M4 +battery" "6 Found village  7 Fill water" "8 Wall +/- S3 hammer  9 Move" "R Chapel  People $settlers" ;;
        craft) panel "W$wood M$metal C$cloth Wear $tool_wear/20" '1 Bandage C2  2 Hammer W1 M2' \
              "3 Coat C4 [$coat] 4 Mask C2 M1" "5 Bike M4 hammer [$bike]" "6 Truck M8 hammer battery" \
              "Truck $truck Fuel $fuel" '7 Hot meal   8 Recharge lamp' "9 Boat W5 M1 [$boat]" ;;
        rest) panel "REST $clock_text Shelter $covered" '1 Wait 1 hour' '2 Sleep 4 hours' '3 Sleep 8 hours' '4 Hunt outside town (90m)' \
             "Food $food Water $water Energy $energy" 'Cold and thirst can kill.' 'Sleep indoors for recovery.' ;;
        routes) panel "REGION $gx_player,$gy_player" "1 Novaya    15,25  ${population[0]} ppl" \
              "2 Rudnik   111,25  ${population[1]} ppl" "3 Most    -81,-39  ${population[2]} ppl" \
              "4 Home $home_x,$home_y" "Bike $bike Truck $truck Fuel $fuel" "Rail$rail > truck > bike > walk" 'Travel costs time and water.' ;;
        market)
            if ((town<0)); then panel 'No market nearby.' 'Use Y for routes.'; return; fi
            prices
            local services=('Heal 6' 'Stone+metal 4' 'Fuel 4')
            name=none
            ((contract)) && name=${town_name[contract-1]}
            panel "${town_name[town]}  ${people[town]} / ${jobs[town]}" "07-21 Clock $clock_text Coins $coins" \
                "< ${products[market_kind]} > Stock ${stock[product]}" "F Buy $price  X Sell $sell_price" "E ${services[town]}" \
                "J Mail: $name" "Rep ${faction[town]} Jobs $quests" 'Arrows select goods' ;;
        cache)
            k="$gx_player,$gy_player,$cache_kind"
            panel "CACHE $((gx_player-level*98304)),$gy_player Z$level" "< ${item_name[cache_kind]} >" "Here ${stores[$k]:-0}  Bag ${bag[cache_kind]:-0}" \
               'Arrows select' 'X Store one   F Take one' "Lost $death_x,$death_y Z$death_level" ;;
        journal)
            local labels=('Collapse' 'Novaya built' 'Rudnik built' 'Most built' 'Survivor' 'Wound' 'Death' 'Roof weathering' 'Caravan sent' 'Caravan arrived' 'Caravan lost' 'Mail delivered' 'Travel' 'Village founded' 'Construction' 'Encounter' 'Won encounter' 'Radio online' 'Chapel repair' 'Birth total' 'Death total' 'Succession' 'Roof collapse' 'Warning' 'Emergency')
            line "HISTORY D$day  Mail $quests"
            for ((i=events-1;i>=0 && i>=events-24 && ${#next[@]}<=height;i--)); do
                ((k=i%24))
                n=${log_num[k]}
                if ((log_code[k]>=8 && log_code[k]<=10)); then n=${town_name[n]}; fi
                line "D${log_day[k]} ${labels[log_code[k]]} $n"
            done
            panel ;;
        death) panel "DIED: ${causes[cause]}" "Generation $generation  Day $day" "Gear $((gx_player-level*98304)),$gy_player Z$level" \
               "Survived $((day-start_day)) days" '1 New survivor in same world' 'Find your gear with O' 'Your village remains.' '0 Save and exit' ;;
    esac
}

campaign_key() {
    local previous=$minutes prior_mode=$mode
    campaign_command "$1"
    if ((!watching && minutes!=previous)); then
        local code j
        printf -v code '%d' "'$1"
        life_history[life_steps%128]="$minutes $code $hp $water $food $energy $pain $bleeding $infection $poison $oxygen $warmth"
        ((++life_steps))
        if [[ $mode == death && $prior_mode != death && $world_file ]]; then
            {
                printf 'TUIGUN-LIFE1 DEATH %s critical=%s day=%s generation=%s\n' "${causes[cause]}" "$critical" "$day" "$generation"
                for ((j=life_steps>128?life_steps-128:0;j<life_steps;j++)); do
                    printf '%s\n' "${life_history[j%128]}"
                done
            } > "$world_file.last-life" || disk_error=1
        fi
    fi
    return 0
}

campaign_command() {
    local key=$1 old_x=$px old_y=$py old_mode=$mode
    notice= dirty=1
    if [[ $key == 0 ]]; then running=0; return; fi
    if [[ $mode == death ]]; then
        if [[ $key == 1 ]]; then inherit_world; save_world; fi
        return
    fi
    if ((alertness<10)) && [[ $key != c && $key != p && $mode == view && $paused == 0 ]]; then
        advance 60 1
        notice='Faint: one hour passes'
        return
    fi
    if [[ $mode == encounter ]]; then
        encounter_action "$key"
        save_world
        return
    fi
    if [[ $key == p || $key == h ]]; then action "$key"; return; fi
    ((paused)) && return
    if [[ $mode == map ]]; then
        case $key in
            m|3|' ') mode=view ;;
            y) if ((!level)); then menu_key=y mode=routes; else notice='Return to floor 0 first'; fi ;;
        esac
        return 0
    fi
    if ((level!=0)) && [[ $mode == view || $mode == map ]] && [[ $key == [ybgj] || $key == ' ' ]]; then
        notice='Return to floor 0 first'
        return
    fi
    if [[ $mode == bag ]]; then
        case $key in
            u|f) use_item "$selected" ;;
            *) action "$key" ;;
        esac
    elif [[ $mode != view && $mode != map ]]; then
        if [[ $key == "$menu_key" || $key == ' ' ]]; then
            mode=view
        else
            case $mode in
                body) [[ $key == d ]] && mode=details ;;
                guide) case $key in
                    w|a) ((guide_page=(guide_page+3)%4)) ;;
                    d|s) ((guide_page=(guide_page+1)%4)) ;;
                esac ;;
                field) field_action "$key" ;;
                civic) civic_action "$key" ;;
                succession) [[ $key == y ]] && succession ;;
                garage) garage_action "$key" ;;
                structure) structure_action "$key" ;;
                exchange) exchange_action "$key" ;;
                council) council "$key" ;;
                market) trade "$key" ;;
                routes) travel "$key" ;;
                restoration) if [[ $key == f ]]; then restore_chapel; fi ;;
                camp) if [[ $key == r ]]; then mode=restoration; else build "$key"; fi ;;
                craft) craft "$key" ;;
                cache) cache_action "$key" ;;
                rest) case $key in
                    1) advance 60 ;;
                    2) advance 240 1 ;;
                    3) advance 480 1 ;;
                    4) hunt ;;
                esac ;;
                *) mode=view ;;
            esac
        fi
    else
        menu_key=$key
        case $key in
            '?') guide_page=0 mode=guide ;;
            '.') stairs 1 ;;
            ',') stairs -1 ;;
            /) mode=council ;;
            c) mode=body ;;
            b) mode=camp ;;
            k) mode=craft ;;
            g) market_kind=0 mode=market ;;
            y) mode=routes ;;
            o) cache_kind=0 mode=cache ;;
            n) mode=journal ;;
            t) mode=rest ;;
            v) mode=field ;;
            '!') if ((!level)); then shoot; fi ;;
            r) advance 1 ;;
            z) salvage ;;
            u) use_item "$belt" ;;
            l) if ((charge)); then ((lamp=1-lamp)); else notice='Use a battery'; fi ;;
            *)
                action "$key"
                if ((px!=old_x || py!=old_y)); then
                    if [[ $key == j || $key == " " ]]; then ((distance+=2)); else ((distance++)); fi
                    ((stamina-=1+(hurts[4]+hurts[5]>0),stamina=stamina<0?0:stamina))
                    advance "$((1+(hurts[4]+hurts[5]>0)+(energy==0)+(stamina==0)+(fatigue>=80)))"
                elif [[ $key == f || $key == 5 ]]; then advance "$((1+(hurts[2]+hurts[3]>0)))"; fi ;;
        esac
    fi
    if [[ $old_mode == "$mode" && $key == [wasd] && $mode != view ]]; then return 0; fi
    ((unsaved++))
    if ((unsaved>=12)) || [[ $mode == death || $old_mode != view || $key == [f5uz.,] ]]; then save_world; fi
    return 0
}
