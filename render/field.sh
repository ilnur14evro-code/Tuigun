room_at_camera() {
    local slot=$((((cy%3+3)%3)*3+(cx%3+3)%3)) x=$(((px>>10)&31)) y=$(((py>>10)&31))
    set -- ${rooms[slot]}
    inside=0
    while (($#>=4)); do
        if ((x>$1 && x<$3 && y>$2 && y<$4)); then inside=1; break; fi
        shift 4
    done
}

# Precompute one radial fan out to the corners of a square.
# Each ray is a list of offsets in a 65-wide local grid. Walk near to far.
fan() {
    local r=$1 edge i j x y a b path
    rays=()
    for ((edge=0;edge<4;edge++)); do
        for ((i=-r;i<r;i++)); do
            case $edge in
                0) a=$r b=$i ;; 1) a=$((-i)) b=$r ;;
                2) a=$((-r)) b=$((-i)) ;; 3) a=$i b=$((-r)) ;;
            esac
            path=
            for ((j=1;j<=r;j++)); do
                ((x=(a*j+(a<0?-1:1)*r/2)/r,y=(b*j+(b<0?-1:1)*r/2)/r))
                ((x*x+y*y>r*r)) && break
                path+=" $((2112+y*65+x))"
            done
            rays+=("$path")
        done
    done
    fan_radius=$r
}

project_label() {
    local u=$(($2-origin_x)) v=$(($3-origin_y))
    ((u>=-31 && u<=31 && v>=-31 && v<=31)) || return 0
    markers[2112+v*65+u]=$1
}

cast() {
    local r=15 ray n x y k mat id i slot prev step a b
    origin_x=$((px>>10)) origin_y=$((py>>10))
    if ((campaign)); then
        ((weather==3 || weather==4 || phase==2 && district==town)) && r=8
        ((hour==6 || hour==19)) && r=7
        if (((night || level<0) && !(at_home && power))); then
            ((r=lamp?11:4))
        fi
    fi
    if ((training_worker && r>5)); then r=5
    fi
    ((fan_radius==r)) || fan "$r"
    glyph=() block=() markers=()
    if ((campaign)); then
        actors
        for id in "${!stores[@]}"; do
            ((stores[$id]>0)) || continue
            x=${id%%,*}; y=${id#*,}; y=${y%,*}
            project_label '*' "$x" "$y"
        done
    fi
    for i in "${!loot_x[@]}"; do
        project_label "${item_icon[loot_type[i]]}" "${loot_x[i]}" "${loot_y[i]}"
    done
    for ray in "${rays[@]}"; do
        prev=2112
        for n in $ray; do
            ((step=n-prev))
            # Never look diagonally through two solid neighbours.
            if ((step==64 || step==66 || step==-64 || step==-66)); then
                ((x=origin_x+prev%65-32,y=origin_y+prev/65-32,
                  a=x+(step==66 || step==-64?1:-1),b=y+(step>0?1:-1)))
                if [[ ${cells[((y%96+96)%96)*96+(a%96+96)%96]} == [BCMDT] &&
                      ${cells[((b%96+96)%96)*96+(x%96+96)%96]} == [BCMDT] ]]; then break; fi
            fi
            prev=$n
            [[ ${block[n]} ]] && break
            [[ ${glyph[n]} ]] && continue
            ((x=origin_x+n%65-32,y=origin_y+n/65-32,k=((y%96+96)%96)*96+(x%96+96)%96))
            mat=${cells[k]}
            case $mat in
                B|C|M)
                    if ((windows[k])); then glyph[n]='='
                    else
                        case $mat in B) glyph[n]='#' ;; C) glyph[n]='%' ;; M) glyph[n]='X' ;; esac
                        block[n]=1
                    fi ;;
                D) glyph[n]='+'; block[n]=1 ;;
                o) glyph[n]='/' ;;
                T) glyph[n]='&'; block[n]=1 ;;
                L) glyph[n]='-'; ((eye<1280)) && block[n]=1 ;;
                *)
                    ((slot=(((y>>5)%3+3)%3)*3+((x>>5)%3+3)%3))
                    if ((campaign && !level && (x&255)>=38 && (x&255)<41 && (y&15)>=2 && (y&15)<=13)); then
                        if ((month==12 || month<=2)); then glyph[n]='_'; else glyph[n]='~'; fi
                    elif ((forest[slot])); then glyph[n]=,
                    elif (((x&15)==0 || (y&15)==0)); then glyph[n]=':'
                    else glyph[n]='.'; fi ;;
            esac
            if [[ ${markers[n]} && ! ${block[n]} ]]; then glyph[n]=${markers[n]}; fi
            [[ ${block[n]} ]] && break
        done
    done
    glyph[2112]=@
    return 0
}

scene() {
    local y x row start
    for ((y=0;y<height;y++)); do
        row=
        ((start=2112+(y-height/2)*65-half))
        for ((x=0;x<=2*half;x++)); do row+="${glyph[start+x]:- } "; done
        line "$padding$row"
    done
}
