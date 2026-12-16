#!/bin/bash
set -euo pipefail
work=$(mktemp -d "$PWD/.build/release.XXXXXX")
echo "$work" > .build/last-release
app="$work/Input Index.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources/Figma"
cp Info.plist "$app/"
cp Resources/{Pastel.icns,arena.py,bridge.py,save.py,motion.py,original.py,figma.py,scan.js,Chrome.html,chrome-bridge} Search/search.py extension-id.txt "$app/Resources/"
cp Figma/{manifest.json,code.js,ui.html} "$app/Resources/Figma/"
cp .build/macos/InputIndex "$app/MacOS/"
python3 packaging/bundle.py "$app/Resources"
codesign --force --sign - "$work/Input Index.app"
codesign --verify --strict --deep "$work/Input Index.app"
(cd "$work" && COPYFILE_DISABLE=1 zip -1Xqr "$work/mac.zip" "Input Index.app")
mv "$work/mac.zip" dist/Input-Index-Mac.zip
python3 packaging/agent_kit.py
