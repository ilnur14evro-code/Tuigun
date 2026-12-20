fps=0 input_us=0 logic_us=0 ray_us=0 buffer_us=0 output_us=0 frame_us=0

clock_us() {
    local stamp=$EPOCHREALTIME
    now=${stamp/./}
}

draw() {
    local a b c reuse_view=0 view_key
    # In observer mode only F can edit the scene without moving the camera.
    if ((watching && !campaign)) && [[ $mode == view ]]; then
        view_key="$px,$py,$angle,$eye,$width,$height,$seed"
        if [[ $cached_view == "$view_key" && $last_key != f ]]; then reuse_view=1; fi
        cached_view=$view_key
    else cached_view=; fi
    clock_us; a=$now
    if [[ $mode == view || $watching == 1 ]] && ((!reuse_view && width>=32 && height>=8)); then cast; fi
    clock_us; b=$now

    compose
    clock_us; c=$now
    printf '%s' "$frame"
    clock_us
    ((ray_us=b-a,buffer_us=c-b,output_us=now-c,
      frame_us=now-a+input_us+logic_us))
    return 0
}

benchmark() {
    local size n start
    for size in 32x16 48x20 56x32 64x24 80x32 120x40; do
        cols=${size%x*} rows=$((${size#*x}+4))
        layout
        clock_us; start=$now
        for ((n=0;n<36;n++)); do
            px=$(((n+1)*1024+512)); stream
            draw
        done >/dev/null
        clock_us
        ((fps=360000000/(now-start)))
        printf '%s 36 frames  %d.%d FPS  %d us/frame (no terminal)\n' "$size" "$((fps/10))" "$((fps%10))" "$(((now-start)/36))"
    done
}

play() {
    [[ -t 0 && -t 1 ]] || { echo 'Open an interactive terminal or use --bench' >&2; return 1; }
    local key start status wait_time
    shopt -s checkwinsize
    trap 'resize=2' WINCH
    tty_state=
    trap 'restore_screen; if ((watching)); then pool_stop; brain_save; elif ((campaign)); then save_world; fi' EXIT
    # Guard against echo between Bash reads when stty is available.
    if command -v stty >/dev/null && tty_state=$(stty -g); then stty -echo || tty_state=; fi
    trap 'exit 130' INT TERM HUP
    if ((watching)); then
        trap '' PIPE
        pool_start
    fi

    printf '\033[?1049h\033[?25l\033[?1006h\033[?1000h'
    local watch_due=0 remaining just_drawn

    while ((running)); do
        if ((resize)); then
            # Bash refreshes checkwinsize after waiting for a child. Only on SIGWINCH.
            if ((resize==2 || !COLUMNS || !LINES)); then ( : ); fi
            cols=${COLUMNS:-48} rows=${LINES:-22}
            layout
            if ((watching)); then pending=0; signature=; trace=(); fi
            dirty=1
        fi
        just_drawn=0
        # Include rendering in the step interval. Always leave a read slot
        # after a slow frame so controls remain responsive on slower phones.
        if ((dirty)); then
            if ((watching && !paused)); then
                clock_us
                watch_due=$((now+delays[speed]))
            fi
            draw; dirty=0
            just_drawn=1
        fi
        # Sleep in read while idle. Exclude waiting for the first key.
        wait_time=0.2
        if ((watching && !paused && width>=32 && height>=8)); then
            clock_us
            ((watch_due)) || watch_due=$((now+delays[speed]))
            if ((helper_count)); then pool_tick; fi
            clock_us
            if ((just_drawn && now>=watch_due)); then watch_due=$((now+1000)); fi
            if ((now>=watch_due)); then
                watch_input tick
                watch_due=0
                continue
            fi
            ((remaining=watch_due-now))
            if ((helper_count && remaining>20000)); then remaining=20000; fi
            printf -v wait_time '0.%06d' "$remaining"
        fi
        IFS= read -rsn1 -t "$wait_time" key
        status=$?
        ((status==1)) && break
        if ((status!=0)); then
            continue
        fi
        clock_us; start=$now
        decode_key
        [[ $tty_state ]] || previous=()
        [[ $key ]] || continue
        clock_us; ((input_us=now-start)); start=$now
        if ((watching)); then watch_input "$key"; watch_due=0; elif ((campaign)); then campaign_key "$key"; else action "$key"; fi
        clock_us; ((logic_us=now-start))
    done
    return 0
}

# Campaign observer. Integer network, 24 signals -> 8 clipped ReLUs
# -> 32 action values. Scale 32. Local glyphs, body and resources.
brain_init() {
    local i
    shopt -s extglob
    controls=(w s a d j x f z drink eat heal rest buyW buyF sell roof well fill mail home stove power found fire novaya rudnik most service cell bandage reload buyMed)
    ((choices=${#controls[@]},out_count=choices*9,parameters=200+out_count))
    delays=(800000 400000 200000 80000 20000)
    speed=2 steps=0 updates=0 pending=0 signature= last_key=- feedback=INIT
    history=() layer=() output=() trace=()
    lifetime_xp=0 saved_xp=0 sync_rounds=0
    learned=0 saved_at=0 memory_slot=1 memory_error=0
    for ((i=0;i<200;i++)); do layer[i]=$((RANDOM%17-8)); done
    for ((i=0;i<out_count;i++)); do output[i]=$((RANDOM%11-5)); done
}

# The central tile is always @. Nearby symbols and status enter the network.
# Compare the surrounding 7x7 patch for novelty, independent of screen size.
observe_scene() {
    local x y i=0 symbol byte
    signature=
    for ((y=-3;y<=3;y++)); do
        for ((x=-3;x<=3;x++)); do
            symbol=${glyph[2112+y*65+x]:- }
            signature+=$symbol
            if ((x*x<=4 && y*y<=4 && (x || y))); then
                printf -v byte '%d' "'$symbol"
                ((pixels[i++]=(byte-64)/2))
            fi
        done
    done
    # The outer samples share space with body and inventory signals.
    if ((campaign)); then
        ((pixels[0]=hp/2-25,pixels[1]=food/2-25,pixels[2]=water/2-25,
          pixels[3]=energy/2-25,pixels[4]=town>=0?24:-24,pixels[5]=at_home?24:-24,
          pixels[18]=bag[0]?24:-24,pixels[19]=bag[1]?24:-24,
          pixels[20]=coins>=8?16:-16,pixels[21]=wood>=2?16:-16,
          pixels[22]=stone>=2?16:-16,pixels[23]=enemy?24:-24))
    fi
    pixels[24]=32
}

brain_choose() {
    local h i a z best=-100000 score
    # A decaying trace makes the same view depend on recent motion.
    for ((i=0;i<24;i++)); do
        ((inputs[i]=(3*pixels[i]+trace[i])/4,trace[i]=(trace[i]+pixels[i])/2))
    done
    inputs[24]=32
    brain_forward
    for ((a=0;a<choices;a++)); do
        ((score=values[a]+RANDOM%7))
        if ((score>best)); then best=$score choice=$a; fi
    done
    if ((RANDOM%100<explore_pct)); then choice=$((RANDOM%choices)); fi
    last_key=${controls[choice]}
    prior=$signature
    utility
    before=$utility_value
    before_time=$minutes
    pending=1
    ((++steps))
}

brain_forward() {
    local h i a z
    for ((h=0;h<8;h++)); do
        z=0
        for ((i=0;i<25;i++)); do
            ((z+=inputs[i]*layer[h*25+i]))
        done
        ((hidden[h]=z<0?0:z>1024?32:z/32))
    done
    hidden[8]=32
    for ((a=0;a<choices;a++)); do
        z=0
        for ((h=0;h<9;h++)); do
            ((z+=hidden[h]*output[a*9+h]))
        done
        ((values[a]=z/32))
    done
}

# One-step prediction error for the chosen action. Backpropagate with
# the old output weights before updating them. Bound both weight sets.
brain_learn() {
    local h i j k w delta err reward
    if [[ $signature == "$prior" ]]; then
        reward=-32 feedback=STILL
    elif seen_before; then
        reward=-12 feedback=SEEN
    else
        reward=24 feedback=NEW
    fi
    if ((campaign)); then
        utility
        ((delta=utility_value-before,reward=reward/2+delta*2))
        if ((hp<=0)); then reward=-60 feedback=DEAD
        elif ((delta>0)); then feedback=GAIN
        elif ((delta<0)); then feedback=LOSS; fi
        ((reward=reward>60?60:reward< -60?-60:reward))
    fi
    result_reward=$reward
    train_action "$reward" 1
    pending=0
    ((++updates,++learned))
}

train_action() {
    local h i j k w delta err
    ((err=($1-values[choice])/$2))
    for ((h=0;h<9;h++)); do
        ((j=choice*9+h,w=output[j]))
        if ((h<8 && hidden[h]>0 && hidden[h]<32)); then
            for ((i=0;i<25;i++)); do
                ((k=h*25+i,delta=err*w*inputs[i]/4096,
                  layer[k]+=delta,layer[k]=layer[k]<-32?-32:layer[k]>32?32:layer[k]))
            done
        fi
        ((w+=err*hidden[h]/256,output[j]=w< -64?-64:w>64?64:w))
    done
}

seen_before() {
    local frame_id
    for frame_id in "${history[@]}"; do
        [[ $frame_id == "$signature" ]] && return 0
    done
    return 1
}

brain_observe() {
    observe_scene
    if ((pending)); then brain_learn; elif ((learned)); then return 0; fi
    history[learned%128]=$signature
    if ((learned-saved_at>=100)); then brain_save; fi
}

watch_input() {
    case $1 in
        0) running=0; return ;;
        p) ((paused=1-paused)); dirty=1; return ;;
        +|=) ((speed<4 && speed++)); dirty=1; return ;;
        -) ((speed>0 && speed--)); dirty=1; return ;;
        n) ((paused)) || return ;;
        tick) ((paused)) && return ;;
        *) return ;;
    esac
    ((width>=32 && height>=8 && !resize)) || return
    brain_choose
    agent_act
}

utility() {
    ((utility_value=hp*2+food+water+energy/2+coins+bag_count*6+wood+stone+metal+
       22*shelter+20*well+15*stove+25*power+30*founded+trust*6))
    return 0
}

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

# Alternating snapshots: a truncated write leaves the other generation intact.
# Store data only, never source a save as Bash code.
brain_save() {
    [[ $brain_file && ( $learned != "$saved_at" || $lifetime_xp != "$saved_xp" ) ]] || return 0
    local slot=$((1-memory_slot)) i
    if {
        printf 'TGN3 %s %s\n%s\n%s\n' "$learned" "$lifetime_xp" "${layer[*]}" "${output[*]}" &&
        printf '%s\n' "${history[@]}" &&
        printf 'END %s\n' "$learned"
    } > "$brain_file.$slot"; then
        saved_at=$learned saved_xp=$lifetime_xp memory_slot=$slot memory_error=0
    else
        memory_error=1
        return 1
    fi
}

brain_read_slot() {
    local slot=$1 total i w n start
    local -a lines a b
    [[ -f $brain_file.$slot ]] || return 1
    mapfile -t lines < "$brain_file.$slot" || return 1
    local xp=0
    if [[ ${lines[0]} =~ ^TGN[23]\ (0|[1-9][0-9]{0,11})\ (0|[1-9][0-9]{0,14})$ ]]; then
        total=${BASH_REMATCH[1]} xp=${BASH_REMATCH[2]}
    else return 1; fi
    ((total+xp>learned+lifetime_xp)) || return 1
    ((n=total<128?total+1:128))
    ((${#lines[@]}==n+4)) && [[ ${lines[n+3]} == "END $total" ]] || return 1
    read -ra a <<< "${lines[1]}"
    read -ra b <<< "${lines[2]}"
    if [[ ${lines[0]} == TGN2* ]] && ((${#b[@]}==63)); then
        for ((i=63;i<out_count;i++)); do b[i]=0; done
    fi
    ((${#a[@]}==200 && ${#b[@]}==out_count)) || return 1
    for w in "${a[@]}"; do [[ $w =~ ^-?(0|[1-9][0-9]?)$ ]] && ((w>=-32 && w<=32)) || return 1; done
    for w in "${b[@]}"; do [[ $w =~ ^-?(0|[1-9][0-9]?)$ ]] && ((w>=-64 && w<=64)) || return 1; done
    for ((i=0;i<n;i++)); do
        [[ ${lines[i+3]} =~ ^[[:print:]]{49}$ ]] || return 1
    done
    layer=("${a[@]}") output=("${b[@]}")
    lifetime_xp=$xp saved_xp=$xp
    learned=$total saved_at=$total memory_slot=$slot feedback=LOAD
    history=("${lines[@]:3:n}")
    return 0
}

brain_load() {
    brain_read_slot 0 || :
    brain_read_slot 1 || :
}

helper_view() {
    cast
    brain_observe
}

helper_loop() {
    trap - EXIT INT TERM HUP WINCH PIPE
    local index=$1 j round training_worker=1 old_pose
    local -a request
    brain_file= save= loot_save= helper_count=0
    history=() trace=() signature= learned=0 steps=0 updates=0 pending=0
    cols=32 rows=18 debug=0 mode=view paused=0
    ((seed=(seed+104729*index)%1000000000,angle=index*9,
      explore_pct=index*20-5))
    street
    campaign_start || return
    layout
    helper_view
    while read -ra request; do
        ((${#request[@]}==parameters+1)) || break
        round=${request[0]}
        layer=("${request[@]:1:200}")
        output=("${request[@]:201:out_count}")
        for ((j=0;j<batch_size;j++)); do
            brain_choose
            agent_act
            helper_view
        done
        printf '%d %s %s\n' "$round" "${layer[*]}" "${output[*]}" || break
    done
}

pool_start() {
    local i
    helper_pid=() helper_in=() helper_out=() busy=() received=()
    shared_steps=0 sync_rounds=0 dispatched=0
    for ((i=1;i<=helper_count;i++)); do
        # Bash warns for concurrent named coprocs. Keep separate handles.
        case $i in
            1) coproc TUI1 { helper_loop 1; } ;;
            2) coproc TUI2 { helper_loop 2; } ;;
            3) coproc TUI3 { helper_loop 3; } ;;
        esac 2>/dev/null
        helper_pid[i]=$!
        local -n pair="TUI$i"
        helper_out[i]=${pair[0]}
        helper_in[i]=${pair[1]}
    done
}

# One bounded request and one reply per pipe. All workers see exactly
# the same checkpoint for a round. Worlds and sensory traces stay local.
pool_send() {
    local i packet
    baseline_weights=("${layer[@]}" "${output[@]}")
    summed=() contributors=0
    ((++dispatched))
    printf -v packet '%d %s' "$dispatched" "${baseline_weights[*]}"
    for i in "${!helper_pid[@]}"; do
        if printf '%s\n' "$packet" 2>/dev/null >&"${helper_in[i]}"; then
            busy[i]=1
        else
            pool_close "$i"
        fi
    done
}

pool_collect() {
    local i fd j waiting=0 timeout=${1:-0} read_limit=${1:-0.3}
    local -a reply
    for i in "${!helper_pid[@]}"; do
        ((busy[i])) || continue
        fd=${helper_out[i]}
        if [[ $timeout == 0 ]] && ! read -r -t 0 -u "$fd" 2>/dev/null; then
            if kill -0 "${helper_pid[i]}" 2>/dev/null; then waiting=1; else pool_close "$i"; fi
            continue
        fi
        if ! read -r -u "$fd" -t "$read_limit" -a reply 2>/dev/null ||
           ((${#reply[@]}!=parameters+1 || reply[0]!=dispatched)); then
            pool_close "$i"
            continue
        fi
        for ((j=0;j<parameters;j++)); do
            ((summed[j]+=reply[j+1]-baseline_weights[j]))
        done
        busy[i]=0
        ((++contributors,received[i]+=batch_size))
    done
    ((waiting==0))
}

# Apply a damped mean delta to the CURRENT main weights so that visible
# steps taken during a round are preserved. Round symmetrically at zero.
pool_merge() {
    local j d v bound denom=$((contributors+1))
    ((contributors)) || return 0
    local -a weights=("${layer[@]}" "${output[@]}")
    for ((j=0;j<parameters;j++)); do
        ((d=summed[j],bound=j<200?32:64,
          v=weights[j]+(d+(d<0?-1:1)*(denom/2))/denom,
          weights[j]=v< -bound?-bound:v>bound?bound:v))
    done
    layer=("${weights[@]:0:200}")
    output=("${weights[@]:200:out_count}")
    ((shared_steps+=contributors*batch_size,lifetime_xp+=contributors*batch_size,++sync_rounds))
    contributors=0
    if ((lifetime_xp-saved_xp>=300)); then brain_save; fi
    return 0
}

pool_tick() {
    ((paused || pending || !${#helper_pid[@]})) && return 0
    if ((dispatched)); then
        pool_collect || return 0
        pool_merge
    fi
    pool_send
}

pool_close() {
    local i=$1 fd
    fd=${helper_in[i]}
    if [[ $fd ]]; then
        printf "stop\n" 2>/dev/null >&"$fd" || :
        exec {fd}>&-
    fi
    wait "${helper_pid[i]}" 2>/dev/null || :
    unset 'helper_pid[i]' 'helper_in[i]' 'helper_out[i]' 'busy[i]'
}

pool_stop() {
    local i
    if ((dispatched && !paused && !pending)); then
        pool_collect 2 && pool_merge
    fi
    for i in "${!helper_pid[@]}"; do pool_close "$i"; done
}
