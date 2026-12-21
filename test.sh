#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
swiftc -swift-version 5 -target arm64-apple-macos14.0 Target.swift Tests/Delivery.swift -o .build/delivery
.build/delivery
say -v Milena -o .build/begin.aiff 'Проверь мой проект, исправь ошибки, но не меняй дизайн.'
say -v Milena -o .build/end.aiff 'Затем запусти тесты и ответь по-русски.'
ffmpeg -loglevel error -y -i .build/begin.aiff -i .build/end.aiff -filter_complex '[0]apad=pad_dur=21[a];[a][1]concat=n=2:v=0:a=1' -ar 16000 -ac 1 .build/pause.wav
ffmpeg -loglevel error -y -f lavfi -i anullsrc=r=16000:cl=mono -t 22 .build/silence.wav
swiftc Engine.swift Tests/main.swift -o .build/check
.build/check .build/pause.wav .build/silence.wav
