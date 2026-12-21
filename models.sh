#!/bin/bash
set -eu
umask 077
export PATH=/usr/bin:/bin
trap 'if [ -n "${pid:-}" ]; then kill "$pid" 2>/dev/null || true; fi; exit 1' TERM INT
dir="$HOME/Library/Application Support/Swarm Voice/Models"
mkdir -p "$dir"
cd "$dir"
fetch() {
  file=${1##*/}
  if [ ! -f "$file" ]; then
    curl -q -fLsS --proto '=https' --retry 4 --connect-timeout 20 --speed-limit 1024 --speed-time 90 -C - "https://huggingface.co/$1" -o "$file.part" &
    pid=$!
    wait "$pid"
    pid=''
    if ! echo "$2  $file.part" | shasum -a 256 -c -; then
      mv "$file.part" "$file.invalid.$$"
      exit 1
    fi
    mv "$file.part" "$file"
  else
    echo "$2  $file" | shasum -a 256 -c -
  fi
}
fetch ggml-org/whisper-vad/resolve/main/ggml-silero-v6.2.0.bin 2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987
fetch ggerganov/whisper.cpp/resolve/main/ggml-medium-q5_0.bin 19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f
fetch unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf 3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597
