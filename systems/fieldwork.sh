# Field supplies. Six package sizes per product change weight, footprint,
# value and usable yield. These IDs also work with the grid, belt and caches.
catalogue() {
    local -a types=(Milk Juice Tea Soda Broth Beans Rye Peas Fish Rice
        Gauze Salve Splint Wrap Balm Plank Board Pole Log Lath
        Bolt Wire Sheet Pipe Gear Flint Brick Shale Lime Granite
        Wool Linen Felt Cotton Canvas)
    local i q id
    for i in "${!types[@]}"; do
        for q in 1 2 3 4 5 6; do
            ((id=5+i*6+q-1))
            item_name[id]="${types[i]} x$q"
            item_icon[id]=?
            ((item_mass[id]=(90+35*(i%5)+70*(i/5))*q,
              item_w[id]=1+(q>3),item_h[id]=1+(q>1)+(q>4)))
        done
    done
}
catalogue

consume_supply() {
    local id=$1
    local q=$(((id-5)%6+1)) family=$(((id-5)/30)) grade=$(((id-5)/6%5))
    ((q+=grade/2))
    case $family in
        0) ((water+=q*7,water=water>100?100:water)) ;;
        1) ((food+=q*7,food=food>100?100:food)) ;;
        2) ((hp+=q*4,hp=hp>100?100:hp)) ;;
        3) ((wood+=q)) ;;
        4) ((metal+=q)) ;;
        5) ((stone+=q)) ;;
        6) ((cloth+=q)) ;;
    esac
}

# Grid weapons use abstract game units. Cover, accuracy and wear apply
# to each shot. A projectile ends at the first creature or solid barrier.
arms=(Scout Ranger Scatter)
reach=(8 13 5)
capacity=(6 4 2)
impact=(15 24 31)
component_name=(Engine Wheels Battery Clutch Brakes)

field_panel() {
    panel "FIELD  ${arms[arm]} $magazine/${capacity[arm]}" \
      "Ammo $rounds  Wear $wear/100" "1 Switch  2 Reload  3 Service" \
      "4 Buy 8 ammo (town, 6 coins)" "5 Workshop  6 Structure" \
      "7 Supply exchange   8 Census" "Q/E Face  ! Fire in field" "w Wolf  r Raider  h Hare"
}

field_action() {
    case $1 in
        1) ((rounds+=magazine,magazine=0,arm=(arm+1)%3)) ;;
        2) reload_arm ;;
        3) if ((metal && wear)); then ((metal--,wear=0)); advance 15; else notice='Need metal and worn weapon'; fi ;;
        4) if ((town>=0 && coins>=6)); then ((coins-=6,rounds+=8,treasury[town]+=6)); advance 5
           else notice='Need town and 6 coins'; fi ;;
        5) mode=garage component=0 ;;
        6) mode=structure ;;
        7) mode=exchange supply=5 ;;
        8) mode=civic ;;
    esac
}

exchange_action() {
    local price
    ((price=item_mass[supply]/200+3))
    case $1 in
        a) ((supply=5+(supply-5+209)%210)) ;;
        d) ((supply=5+(supply-5+1)%210)) ;;
        w) ((supply=5+(supply-5+204)%210)) ;;
        s) ((supply=5+(supply-5+6)%210)) ;;
        f|x)
            if ((town<0 || hour<7 || hour>=21 || !population[town])); then notice='Need open market'; return; fi
            if [[ $1 == f ]]; then
                ((coins>=price)) || { notice='Not enough coins'; return; }
                receive "$supply" || return
                ((coins-=price,treasury[town]+=price))
            else
                ((treasury[town]>=price/2)) && take_kind "$supply" || { notice='Missing item or town funds'; return; }
                ((coins+=price/2,treasury[town]-=price/2))
            fi
            advance 5 ;;
    esac
}

garage_action() {
    local j=$component
    case $1 in
        a|w) ((component=(j+4)%5)) ;;
        d|s) ((component=(j+1)%5)) ;;
        f)
            if ((!truck || !bag[4] || metal<2 || components[j]>=100)); then notice='Truck hammer M2 and damage'; return; fi
            ((metal-=2,components[j]+=45,components[j]=components[j]>100?100:components[j]))
            wear_tool
            advance 45 ;;
    esac
}

drive() {
    local i loss
    ((truck && fuel)) || return 1
    for i in 0 1 2 3 4; do
        if ((components[i]<=0)); then notice="Broken ${component_name[i]}"; return 1; fi
    done
    ((fuel--))
    for i in 0 1 2 3 4; do
        ((loss=1+($1/60+i+weather)%7,components[i]-=loss,components[i]=components[i]<0?0:components[i]))
    done
    return 0
}

# The roof bears its own load plus snow. Two independent braces carry it;
# nearby player masonry can supply additional bearing points.
stability() {
    local key x y
    ((bearing=braces*3,load=shelter*2+(month==12 || month<=2)*2))
    for key in "${!mods[@]}"; do
        [[ ${mods[$key]} == C ]] || continue
        x=${key%%,*}; y=${key#*,}; y=${y%,*}
        ((x=x*32+(${key##*,}%32),y=y*32+${key##*,}/32))
        (((x-home_x)**2+(y-home_y)**2<=9)) && ((bearing+=2))
    done
    if ((shelter && (bearing<load || roof_hp<=0))); then
        shelter=0 power=0 roof_hp=0
        ((stone++,wood++))
        if ((at_home)); then wound 12 1; fi
        log_event 22 "$day"
        notice='Roof fell! Salvaged W1 S1'
        locate
    fi
    return 0
}

weathering() {
    local key changed=0
    ((shelter)) && ((roof_hp-=1+(weather>=2)+(!power)))
    for key in "${!mods[@]}"; do
        ((integrity[$key]-=1+(weather>=2)))
        if ((integrity[$key]<=0)); then unset 'mods[$key]' 'integrity[$key]'; changed=1; fi
    done
    ((changed)) && reload_area
    stability
}

structure_action() {
    ((at_home)) || { notice='Return home'; return; }
    case $1 in
        1) ((wood>=2 && braces<5)) || { notice='Need W2, max 5'; return; }
           ((wood-=2,braces++)) ;;
        2) ((braces)) || return
           ((braces--,wood++)) ;;
        3) ((wood && shelter && roof_hp<100)) || { notice='Need wood and damaged roof'; return; }
           ((wood--,roof_hp+=35,roof_hp=roof_hp>100?100:roof_hp)) ;;
        *) return ;;
    esac
    stability
    advance 20
}

reload_arm() {
    local n=$((capacity[arm]-magazine))
    ((n>rounds)) && n=$rounds
    if ((n<=0)); then notice='Full or no ammo'; return; fi
    ((magazine+=n,rounds-=n))
    advance 2
}

mob_start() {
    local i k
    beast_x=() beast_y=() beast_kind=() beast_hp=() beast_alert=()
    for i in 1 2 3 4 5 6; do
        ((beast_x[i]=gx_player+((i%3)-1)*2,beast_y[i]=gy_player+(i%2?1:-1)*(7+i),
          beast_kind[i]=1+(i%3),beast_hp[i]=beast_kind[i]==3?6:14+beast_kind[i]*4))
        ((k=((beast_y[i]%96+96)%96)*96+(beast_x[i]%96+96)%96))
        if [[ ${cells[k]} == [BCMDLT] ]] || river_at "${beast_x[i]}" "${beast_y[i]}"; then
            beast_hp[i]=0
        fi
    done
}

mobile_tick() {
    local i x y d step tx ty k j blocked sign mx my prey nearest gap
    ((level || enemy || hp<=0)) && return
    if ((!beast_hp[1] && !beast_hp[2] && !beast_hp[3] && !beast_hp[4] && !beast_hp[5] && !beast_hp[6])) ||
        (((beast_x[1]-gx_player)**2+(beast_y[1]-gy_player)**2>900)); then mob_start; fi
    for i in 1 2 3 4 5 6; do
        ((beast_hp[i]>0)) || continue
        ((x=beast_x[i],y=beast_y[i],d=(x-gx_player)**2+(y-gy_player)**2,
          sign=beast_kind[i]==3?-1:1))
        if ((d<=1 && sign==1 && town<0 && !at_home && !covered)); then
            ((focus=i,enemy=beast_kind[i],foe_hp=beast_hp[i]))
            mode=encounter
            log_event 15 "$enemy"
            break
        fi
        ((mx=(x<gx_player)-(x>gx_player),my=(y<gy_player)-(y>gy_player)))
        # Wolves hunt nearby hares, hares flee the closest threat.
        # A wounded raider disengages. Noise overrides the hunting routine.
        prey=0 nearest=37
        if ((beast_kind[i]!=2 && !beast_alert[i])); then
            for j in 1 2 3 4 5 6; do
                ((beast_hp[j]>0 && beast_kind[i]+beast_kind[j]==4)) || continue
                ((gap=(beast_x[j]-x)**2+(beast_y[j]-y)**2))
                if ((gap<nearest && (gap<d || town>=0))); then prey=$j nearest=$gap; fi
            done
        fi
        if ((prey)); then
            if ((nearest<=1 && sign==1)); then
                ((beast_hp[prey]=0,beast_hp[i]+=3))
                continue
            fi
            ((mx=(x<beast_x[prey])-(x>beast_x[prey]),my=(y<beast_y[prey])-(y>beast_y[prey])))
        elif ((d>64 && !beast_alert[i] || town>=0 || covered)); then
            ((step=(minutes+i*11+seed)%4,mx=(step==1)-(step==3),my=(step==0)-(step==2)))
        elif ((beast_kind[i]==2 && beast_hp[i]<8)); then
            sign=-1
        fi
        ((beast_alert[i]>0)) && ((beast_alert[i]--))
        for j in 0 1 2; do
            tx=$x ty=$y
            if ((j==2)); then ((tx+=i%2?1:-1))
            elif (((minutes+i+j)%2)); then ((tx+=mx*sign)); else ((ty+=my*sign)); fi
            ((tx==x && ty==y || tx==gx_player && ty==gy_player)) && continue
            ((k=((ty%96+96)%96)*96+(tx%96+96)%96))
            [[ ${cells[k]} == [BCMDLT] ]] && continue
            river_at "$tx" "$ty" && continue
            blocked=0
            for step in 1 2 3 4 5 6; do
                ((beast_hp[step]>0 && beast_x[step]==tx && beast_y[step]==ty)) && blocked=1
            done
            ((blocked)) && continue
            beast_x[i]=$tx beast_y[i]=$ty
            break
        done
    done
}

shoot() {
    local i j x y k id damage penalty=0
    if ((!magazine || wear>=100)); then notice='V: reload or service'; return 1; fi
    ((magazine--,wear+=2+arm,wear=wear>100?100:wear))
    direction
    notice='Miss'
    for i in 1 2 3 4 5 6; do beast_alert[i]=8; done
    for ((j=1;j<=reach[arm];j++)); do
        ((x=gx_player+j*dx/1024,y=gy_player+j*dy/1024,k=((y%96+96)%96)*96+(x%96+96)%96))
        id="$((x>>5)),$((y>>5)),$(((y&31)*32+(x&31)))"
        if [[ ${mods[$id]} ]]; then
            ((integrity[$id]-=impact[arm]))
            notice="Wall HP ${integrity[$id]}"
            if ((integrity[$id]<=0)); then
                unset 'mods[$id]' 'integrity[$id]'
                reload_area; stability
                notice='Wall collapsed'
            fi
            break
        fi
        if [[ ${cells[k]} == [BCMDT] ]] && ((!windows[k])); then notice='Blocked'; break; fi
        [[ ${cells[k]} == L ]] && ((penalty+=7))
        for i in 1 2 3 4 5 6; do
            ((beast_hp[i]>0 && beast_x[i]==x && beast_y[i]==y)) || continue
            rand_below 100
            ((roll_value<98-3*j-wear/4-penalty+8*(eye<1280))) || break 2
            ((damage=impact[arm]-j-penalty-(beast_kind[i]==2?3:0),damage=damage<1?1:damage,beast_hp[i]-=damage))
            notice="Hit $damage HP left ${beast_hp[i]}"
            if ((beast_hp[i]<=0)); then
                ((kills++,cloth++))
                if ((beast_kind[i]==3)); then receive 1; else ((coins+=3)); fi
                notice='Target down'
            fi
            break 2
        done
    done
    advance 1
}
