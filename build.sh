#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/macos dist
runtime=.build/tools/cpython-3.12.16-macos-aarch64-none
if [[ ! -x "$runtime/bin/python3.12" ]]; then
 uv python install 3.12.16 --install-dir "$PWD/.build/tools" --no-bin
fi
uv pip install --python "$runtime/bin/python3.12" --break-system-packages -r packaging/requirements.txt
swiftc -O -whole-module-optimization -parse-as-library -target arm64-apple-macosx26.0 -module-cache-path "$PWD/.build/cache" Sources/*.swift -o .build/macos/InputIndex
bash packaging/package.sh
