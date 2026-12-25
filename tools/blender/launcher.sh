#!/bin/bash
# Runs tools/guest/Blender-Metal.command as a user would, on a real Blender 3.6: launcher.sh OUT
set -u
mkdir -p "$1"; OUT=$(cd "$1" && pwd); HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
F=blender-3.6.23-macos-arm64.dmg; SITE=https://download.blender.org/release/Blender3.6
curl -fsSL --retry 3 "$SITE/$F" -o "$W/b.dmg" && curl -fsSL "$SITE/blender-3.6.23.sha256" -o "$W/sums" || exit 1
[ "$(awk -v f="$F" '$2 == f || $2 == "*" f {print $1}' "$W/sums")" = "$(shasum -a 256 "$W/b.dmg" | cut -d' ' -f1)" ] || exit 1
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$W/dmg" "$W/b.dmg" || exit 1
ditto "$W/dmg/Blender.app" /Applications/Blender36.app; hdiutil detach -quiet "$W/dmg"
export SHOT="$OUT/window.png"
bash "$HERE/../guest/Blender-Metal.command" --factory-startup --python "$HERE/shot.py" > "$OUT/run.log" 2>&1 &
pid=$! n=0
while kill -0 $pid 2>/dev/null && [ $n -lt 300 ]; do sleep 1; n=$((n + 1)); done
kill -0 $pid 2>/dev/null && { screencapture -x "$OUT/screen.png"; pkill -9 -x Blender; }
wait $pid; cat "$OUT/run.log"; cp "$HOME/Desktop/Blender-Metal.txt" "$OUT/" 2>/dev/null
cp ~/Library/Logs/DiagnosticReports/Blender* "$OUT/" 2>/dev/null
grep -q 'BLENDER-WINDOW-OK .* METAL' "$OUT/run.log" && [ -s "$SHOT" ]
