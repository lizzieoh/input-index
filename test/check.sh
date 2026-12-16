#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
for file in Chrome/*.js Resources/*.js Figma/*.js; do node --check "$file"; done
bash -n packaging/package.sh
bash -n build.sh
python3 -B test/save_destination.py
python3 - <<'PY'
from pathlib import Path
import hashlib,base64,json,struct,subprocess,sys
for p in list(Path("Resources").glob("*.py"))+[Path("Search/search.py")]:
    compile(p.read_text(),str(p),'exec')
manifest=json.loads(Path("Chrome/manifest.json").read_text())
key=base64.b64decode(manifest["key"])
assert ''.join(chr(97+int(c,16)) for c in hashlib.sha256(key).hexdigest()[:32])==Path("extension-id.txt").read_text().strip()
for name in manifest["icons"].values():
    assert (Path('Chrome')/name).is_file()
data=subprocess.check_output([sys.executable,"-I","-B","Resources/bridge.py"],input=struct.pack("=I",2)+b"{}")
assert json.loads(data[4:])=={'error':'No media selected'}
print("Manifest, ID and native messaging response verified")
PY
for check in test/{link-scan,lazy-scan,video-scan,figma-check}.js; do node "$check"; done
swiftc -whole-module-optimization -module-cache-path "$PWD/.build/cache" Sources/{Analyze,Catalog,Cloud,Removal,FigmaQueue,ImportPacket}.swift test/BatchCheck.swift -o .build/batch
.build/batch
swiftc -whole-module-optimization -module-cache-path "$PWD/.build/cache" Sources/{ReferenceBoard,BoardTransform}.swift test/BoardCheck.swift -o .build/boards
.build/boards
swiftc -whole-module-optimization -module-cache-path "$PWD/.build/cache" Sources/CanvasExport.swift test/CanvasExportCheck.swift -o .build/exports
.build/exports
python3 -B test/import_local.py
if [[ -x .build/tools/cpython-3.12.16-macos-aarch64-none/bin/python3.12 ]]; then
 .build/tools/cpython-3.12.16-macos-aarch64-none/bin/python3.12 -I -B test/workflow.py
fi
