#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
stage=$(mktemp -d .build/dmg.XXXXXX)
app="$stage/Swarm Voice.app"
image=".build/Swarm-Voice-$version-arm64.dmg"
ditto ".build/Swarm Voice.app" "$app"
plutil -replace LSMinimumSystemVersion -string 27.0 "$app/Contents/Info.plist"
cp models.sh LICENSE "$app/Contents/Resources/"
python3 bundle-tools.py "$app"
codesign --force --sign - --identifier local.swarmvoice.mac "$app"
codesign --verify --deep --strict "$app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -fs HFS+ -volname "Swarm Voice $version" -srcfolder "$stage" -format UDZO "$image"
hdiutil verify "$image"
(cd .build && shasum -a 256 "${image##*/}" > "${image##*/}.sha256")
