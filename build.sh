#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build dist
work=$(mktemp -d "$PWD/.build/preview.XXXXXX")
app="$work/Input Index.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources/Figma"
cp Info.plist "$app/"
cp Resources/{Pastel.icns,arena.py,bridge.py,save.py,original.py,figma.py,scan.js} Search/search.py "$app/Resources/"
cp Figma/{manifest.json,code.js,ui.html} "$app/Resources/Figma/"
swiftc -O -parse-as-library -target arm64-apple-macosx26.0 -module-cache-path "$PWD/.build/cache" Sources/*.swift -o "$app/MacOS/InputIndex"
codesign --force --sign - "$work/Input Index.app"
codesign --verify --strict --deep "$work/Input Index.app"
cp Setup.command extension-id.txt README.md "$work/"
mkdir "$work/Input Index for Mac"
mv "$work/Input Index.app" "$work/Setup.command" "$work/extension-id.txt" "$work/README.md" "$work/Input Index for Mac/"
zipfile="$PWD/dist/Input-Index-Mac.zip"
(cd "$work" && COPYFILE_DISABLE=1 zip -Xqr "$work/mac.zip" "Input Index for Mac")
mv "$work/mac.zip" "$zipfile"
zip -Xq "$work/chrome.zip" Chrome/{icon*.png,manifest.json,popup.html,popup.js,worker.js,scan.js}
mv "$work/chrome.zip" dist/Input-Index-Chrome.zip
(cd dist && shasum -a 256 Input-Index-{Chrome,Mac}.zip > SHA256SUMS)
