#!/bin/bash
set -eu
export PATH=/usr/bin:/bin
r="${1:-$PWD/.build/relocated/Input Index.app/Contents/Resources}"
b="$r/Runtime/bin"
fixture=$(mktemp -d)
"$b/python3.12" -I -B test/import_local.py "$r/save.py"
"$b/ffmpeg" -v error -f lavfi -i color=c=blue:s=320x240:d=1 -c:v libx264 -pix_fmt yuv420p "$fixture/demo.mp4"
"$b/ffprobe" -v error -show_entries stream=codec_name "$fixture/demo.mp4"
"$b/ffmpeg" -v error -i "$fixture/demo.mp4" -f null -
d="$fixture/Pictures/Input Index"
mkdir -p "$d/.thumbs"
cp Chrome/icon128.png "$d/.thumbs/sample.jpg"
echo '[{"id":"sample"}]' > "$d/.library.json"
HOME="$fixture" "$b/python3.12" -I -B "$r/search.py" index
test "$(sqlite3 "$fixture/Library/Caches/Input Index/clip-b32-v1.sqlite" 'select count(*) from vectors')" = 1
HOME="$fixture" "$b/python3.12" -I -B "$r/search.py" query 'abstract pastel'
"$b/python3.12" -I -B test/workflow.py "$r"
"$b/python3.12" -I -B test/search_worker.py "$r"
