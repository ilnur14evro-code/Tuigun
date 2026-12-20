#!/usr/bin/env bash
# Standalone repair for an existing Tuigun installation. No learner writes.
set -euo pipefail
umask 077
game=${1:-"$HOME/Tuigun-current"}
data=$HOME/.tuigun-ai
digest=ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a
url=https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf
mkdir -p "$data"
log=$data/setup-qwen.log
verify() {
    printf '%s  %s\n' "$digest" "$1" | sha256sum -c -
}
setup() {
    stage=game
    trap 'code=$?; echo "FAILED: $stage (exit $code). Log: $log" >&2; exit "$code"' ERR
    [[ -f $game/run.sh && -f $game/ai/native.so ]]
    stage=llama-cli
    echo '[1/3] Checking llama-cli'
    cli=${TUIGUN_CLI:-"$data/llama/build/bin/llama-cli"}
    if ! command -v "$cli" >/dev/null; then
        cli=llama-cli
        if ! command -v llama-cli >/dev/null; then
            echo 'Installing Termux package llama-cpp'
            command -v pkg
            pkg install -y llama-cpp
        fi
    fi
    command -v "$cli"
    export TUIGUN_CLI="$cli"
    stage=model
    echo '[2/3] Qwen3 0.6B Q4_K_M'
    if [[ -e $data/qwen.gguf ]]; then
        verify "$data/qwen.gguf"
    else
        stage=storage
        free=$(df -Pk "$data" | awk 'END {print $4}')
        echo "Available: $free KiB. Required: 524288 KiB"
        [[ $free =~ ^[0-9]+$ && $free -ge 524288 ]]
        stage=download
        part=$(mktemp "$data/qwen.XXXXXXXX")
        trap 'rm -f -- "$part"' EXIT
        curl -fL --connect-timeout 30 --retry 2 "$url" -o "$part"
        stage=checksum
        verify "$part"
        mv "$part" "$data/qwen.gguf"
    fi
    stage=check-qwen
    echo '[3/3] Testing a real offline reply'
    bash "$game/run.sh" check-qwen --model "$data/qwen.gguf"
}
setup 2>&1 | tee "$log"
