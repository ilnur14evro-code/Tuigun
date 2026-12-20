#!/usr/bin/env bash
if ((BASH_VERSINFO[0]<5)); then echo 'Bash 5+ required'; exit 1; fi
export LC_ALL=C
root=${BASH_SOURCE[0]%/*}
[[ $root == "${BASH_SOURCE[0]}" ]] && root=.
for module in config world/street core/input core/actions render/field render/screen core/engine; do
    source "$root/$module.sh" || exit 1
done
if [[ -f $root/systems/state.sh ]]; then
    for module in state time work region interface frontier life fieldwork survival; do
        source "$root/systems/$module.sh" || exit 1
    done
elif [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    echo 'New modules required. Run: bash ~/Tuigun-current/update.sh' >&2
    exit 1
fi
if [[ ${BASH_SOURCE[0]} == "$0" && ! $1 ]]; then loot_save="$HOME/.tuigun-$seed.loot"; save="$HOME/.tuigun-$seed.doors"; fi
street
if [[ ${BASH_SOURCE[0]} == "$0" && $1 == --watch ]]; then
    if [[ -x $root/run.sh && -f $root/ai/native.so && ! $TUIGUN_CLASSIC ]]; then
        exec bash "$root/run.sh" hybrid --agents "${TUIGUN_HELPERS:-auto}"
    fi
    helper_count=0
    batch_size=${TUIGUN_BATCH:-6}
    [[ $batch_size =~ ^([1-9]|1[0-6])$ ]] || { echo "TUIGUN_BATCH: 1..16" >&2; exit 1; }
    [[ $helper_count =~ ^[0-3]$ ]] || { echo "TUIGUN_HELPERS: 0..3" >&2; exit 1; }
    watching=1; brain_file="$HOME/.tuigun-$seed.brain"; brain_init; brain_load; fi
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    case $1 in
        --watch) campaign_start && play ;;
        --bench) benchmark ;;
        --help) echo 'bash game.sh [--bench | --watch] | TUIGUN_HELPERS=auto,0,1,2,3,4,8 (hybrid) | Arrows or WASD, tap to walk, F I M X J ? 0' ;;
        "") campaign_start && play ;;
        *) echo "Use --watch, --bench or no arguments" >&2; exit 2 ;;
    esac
fi
