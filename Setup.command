#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
app="$PWD/Input Index.app"
support="$HOME/Library/Application Support/Input Index"
hosts="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
python="$support/runtime/bin/python3"
[[ -x "$app/Contents/MacOS/InputIndex" ]] || { echo 'Keep Setup.command beside Input Index.app in the extracted Mac download.'; exit 1; }
[[ $(uname -m) == arm64 ]] && [[ $(sw_vers -productVersion | cut -d. -f1) -ge 26 ]] || { echo 'Requires Apple silicon and macOS 26 or newer.'; exit 1; }
command -v brew >/dev/null || { echo 'Install Homebrew from https://brew.sh and retry.'; exit 1; }
echo 'Checking Python 3.12, FFmpeg and Node. Installing missing tools via Homebrew.'
for tool in python@3.12 ffmpeg node; do
  brew list --versions "$tool" >/dev/null 2>&1 || brew install "$tool"
done
umask 077
mkdir -p "$support" "$hosts" "$HOME/Pictures/Input Index"
/opt/homebrew/bin/python3.12 -m venv "$support/runtime"
"$python" -I -m pip install --upgrade 'yt-dlp[default]'
"$python" -I - "$app" "$hosts" "$support" "$(cat extension-id.txt)" <<'PY'
import json,pathlib,shlex,sys,re
app,hosts,support=map(pathlib.Path,sys.argv[1:4])
extension=sys.argv[4]
assert re.fullmatch('[a-p]{32}',extension)
launch=support/'chrome-bridge'
bridge=app/'Contents/Resources/bridge.py'
launch.write_text('#!/bin/sh\nexec '+shlex.join([sys.executable,'-I','-B',str(bridge)])+' "$@"\n')
launch.chmod(0o700)
name='app.inputindex.chrome'
(hosts/(name+'.json')).write_text(json.dumps(dict(name=name,description='Input Index for Chrome',type='stdio',path=str(launch),allowed_origins=['chrome-extension://'+extension+'/']),indent=2))
PY
echo 'Open Input Index.app. Extract the separate Chrome ZIP.'
echo 'Open chrome://extensions → Developer mode → Load unpacked → Chrome.'
echo 'Keep both folders in place. If you move the Mac folder, rerun Setup.command.'
if [[ "${1:-}" == "--visual-search" ]]; then
  "$python" -I -m pip install numpy onnxruntime Pillow tokenizers
  mkdir -p "$support/Models"
  cd "$support/Models"
  fetch_model() {
    local file="${1##*/}"
    curl --fail --location --retry 2 --output "$file.part" "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/$1"
    echo "$2  $file.part" | shasum -a 256 -c -
    mv "$file.part" "$file"
  }
  fetch_model tokenizer.json f7f3b7af117d467b58374797691a6438d3e6b9e9cef800dfd5dced7f697a90cd
  fetch_model onnx/text_model_quantized.onnx 73baab855d406190da9faa498cfedf65f15cf309f4cc7385b7b032e6d08e5c3a
  fetch_model onnx/vision_model_quantized.onnx 583fd1110a514667812fee7d684952aaf82a99b959760c8d7dca7e0ab9839299
  echo 'Visual search installed. Restart Input Index to index your library.'
fi
