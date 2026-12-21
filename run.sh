#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")"
mode=${1:-menu}
if (($#)); then shift; fi
case "$mode" in
    menu) exec bash menu.sh ;;
    play) exec bash game.sh ;;
    benchmark) exec bash game.sh --bench ;;
    classic) export TUIGUN_CLASSIC=1; exec bash game.sh --watch ;;
    watch|hybrid|train|evaluate|check-qwen|reset|replay)
        [[ -s ai/native.so ]] && command -v python3 >/dev/null || {
            echo 'Run bash install.sh first. Manual game: bash game.sh' >&2; exit 1; }
        if [[ -x $HOME/.tuigun-ai/llama/build/bin/llama-cli ]]; then
            export TUIGUN_CLI=${TUIGUN_CLI:-"$HOME/.tuigun-ai/llama/build/bin/llama-cli"}
        fi
        exec python3 -B ai/main.py "$mode" "$@" ;;
    *) echo './run.sh menu|play|watch|hybrid|train|evaluate|check-qwen|reset|replay|benchmark|classic' >&2; exit 2 ;;
esac
