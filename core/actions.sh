agent_act() {
    local n kind
    if ((!campaign)); then action "$last_key"; return; fi
    dirty=1 notice=
    if [[ $mode == death ]]; then
        inherit_world
        before=0
        utility; before=$utility_value
        return
    fi
    if [[ $mode == encounter ]]; then
        last_key="fight$((choice%5+1))"
        encounter_action "$((choice%5+1))"
        return
    fi
    case $last_key in
        drink|eat|heal)
            case $last_key in drink) kind=0 ;; eat) kind=1 ;; heal) kind=2 ;; esac
            for n in "${!carried[@]}"; do
                if ((carried[n]==kind)); then use_item "$n"; break; fi
            done ;;
        rest) advance 240 1 ;;
        buyW) market_kind=0; trade f ;;
        buyF) market_kind=1; trade f ;;
        sell) market_kind=1; trade x ;;
        roof) build 2 ;;
        well) build 4 ;;
        fill) build 7 ;;
        stove) build 3 ;;
        power) build 5 ;;
        found) build 6 ;;
        mail) trade j ;;
        home) travel 4 ;;
        fire) shoot ;;
        novaya) travel 1 ;;
        rudnik) travel 2 ;;
        most) travel 3 ;;
        service) trade e ;;
        cell) market_kind=3; trade f ;;
        bandage) craft 1 ;;
        reload) reload_arm ;;
        buyMed) market_kind=2; trade f ;;
        *) campaign_key "$last_key" ;;
    esac
    if ((minutes==before_time && hp>0)); then advance 1; fi
}

