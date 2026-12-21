#!/usr/bin/env bash
set -eu
cd -- "$(dirname -- "$0")"
umask 077
ask() {
    [[ -t 0 ]] || return 1
    local reply
    read -r -p "$1 [y/N] " reply && [[ $reply == [Yy] ]]
}
space() {
    local free
    free=$(df -Pk . | awk 'END {print $4}')
    [[ $free =~ ^[0-9]+$ ]] && ((free>$1)) || { echo "Need $1 KiB free"; return 1; }
}
echo "Tuigun / $(uname -m)"
case $(uname -m) in aarch64|arm64|x86_64) ;; *) echo 'Untested architecture';; esac
((BASH_VERSINFO[0]>=5)) || exit 1
space 131072
if [[ -f SHA256SUMS ]]; then sha256sum -c SHA256SUMS; fi
packages=()
command -v python3 >/dev/null || packages+=(python)
command -v c++ >/dev/null || packages+=(clang)
command -v flock >/dev/null || packages+=(util-linux)
if ((${#packages[@]})); then
    if command -v pkg >/dev/null && ask "Install ${packages[*]} using pkg?"; then
        pkg install -y "${packages[@]}"
    else
        echo "For AI install ${packages[*]}. Manual play still works via bash game.sh"
        exit 1
    fi
fi
python3 -c 'import sys; assert sys.version_info >= (3,10), "Need Python 3.10+"'
c++ -O3 -std=c++17 -fPIC -shared ai/model.cpp -o ai/native.so.tmp
mv -f ai/native.so.tmp ai/native.so
chmod +x run.sh install.sh update.sh
for test in tests/*.sh; do bash "$test"; done
python3 -B tests/learning.py
python3 -B tests/qwen.py
echo 'Ready. Run ./run.sh (menu), ./run.sh play or ./run.sh hybrid'
optional_model() {
    local data=$HOME/.tuigun-ai
    local digest=ac2d97712095a558e31573f62f466a3f9d93990898b0ec79d7c974c1780d524a
    mkdir -p "$data"
    if ! command -v llama-cli >/dev/null && [[ ! -x $data/llama/build/bin/llama-cli ]]; then
        space 3145728
        if ! command -v cmake >/dev/null || ! command -v git >/dev/null || ! command -v make >/dev/null; then
            command -v pkg >/dev/null && ask 'Install cmake git make?' || exit 1
            pkg install -y cmake git make
        fi
        [[ -d $data/llama/.git ]] || git clone --depth 1 https://github.com/ggml-org/llama.cpp "$data/llama"
        cmake -S "$data/llama" -B "$data/llama/build" -DCMAKE_BUILD_TYPE=Release -DGGML_OPENMP=OFF -DLLAMA_OPENSSL=OFF
        cmake --build "$data/llama/build" --target llama-cli -j2
    fi
    space 524288
    if [[ ! -f $data/qwen.gguf ]]; then
        curl -fL --retry 2 https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf -o "$data/qwen.part"
        printf '%s  %s\n' "$digest" "$data/qwen.part" | sha256sum -c -
        mv "$data/qwen.part" "$data/qwen.gguf"
    fi
    printf '%s  %s\n' "$digest" "$data/qwen.gguf" | sha256sum -c -
}
if [[ ${1:-} == --qwen ]] || { [[ ${1:-} != --no-llm ]] && ask 'Optional Qwen3 397 MB + build llama.cpp?'; }; then
    set +e
    (set -e; optional_model)
    code=$?
    set -e
    if ((code)); then echo 'Optional setup failed. Use --no-llm.' >&2; fi
fi
