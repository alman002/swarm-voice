#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=".build/Swarm Voice.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -O -target arm64-apple-macos14.0 main.swift ModelSetup.swift Engine.swift Recorder.swift Views.swift Target.swift -o "$app/Contents/MacOS/SwarmVoice"
cp Info.plist "$app/Contents/"
cp SwarmVoice.icns "$app/Contents/Resources/"
codesign --force --sign - --identifier local.swarmvoice.mac "$app"
codesign --verify --strict "$app"
