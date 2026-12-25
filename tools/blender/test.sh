#!/bin/bash
# Opens Blender's window on a virtual Mac, two ways, and keeps logs and pictures in $1.
#   test.sh OUT 3.6 opengl   an old Blender on macOS's software OpenGL
#   test.sh OUT 4.5 metal    a Blender as it comes, then a re-signed copy with tier2.m loaded
set -u
OUT=$1 SERIES=$2 BACKEND=$3
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
W=$(mktemp -d)

xcrun clang -fobjc-arc -O1 "$HERE/probe.m" -framework Foundation -framework Metal -framework OpenGL -o "$W/probe" || exit 1
sw_vers | tee "$OUT/probe.txt"
"$W/probe" 2>&1 | tee -a "$OUT/probe.txt"
"$W/probe" encoder 2>&1 | tee -a "$OUT/probe.txt"
echo "encoder probe: exit ${PIPESTATUS[0]}" | tee -a "$OUT/probe.txt"

SITE=https://download.blender.org/release/Blender$SERIES
DMG=$(curl -fsSL "$SITE/" | grep -oE "blender-$SERIES\.[0-9]+-macos-arm64\.dmg" | sort -uV | tail -1)
[ -n "$DMG" ] || { echo "no Blender $SERIES for arm64 at $SITE"; exit 1; }
echo "downloading $DMG"
curl -fsSL --retry 3 "$SITE/$DMG" -o "$W/blender.dmg" || exit 1
curl -fsSL "$SITE/${DMG%-macos-arm64.dmg}.sha256" -o "$W/sums" || exit 1
SUM=$(awk -v f="$DMG" '$2 == f || $2 == "*" f {print $1}' "$W/sums")
[ -n "$SUM" ] && [ "$SUM" = "$(shasum -a 256 "$W/blender.dmg" | cut -d' ' -f1)" ] || { echo "checksum mismatch"; exit 1; }
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$W/dmg" "$W/blender.dmg" || exit 1
ditto "$W/dmg/Blender.app" "$W/Blender.app"
hdiutil detach -quiet "$W/dmg"

# try NAME [VAR=value ...] -- arguments: run Blender for at most 4 minutes; good only if its window was drawn
try() {
    local name=$1; shift
    local vars=()
    while [ "$1" != -- ]; do vars+=("$1"); shift; done
    shift
    env SHOT="$OUT/$name.png" ${vars[@]+"${vars[@]}"} "$W/Blender.app/Contents/MacOS/Blender" "$@" \
        --factory-startup --python "$HERE/shot.py" >"$OUT/$name.log" 2>&1 &
    local pid=$! n=0 status
    while kill -0 $pid 2>/dev/null && [ $n -lt 240 ]; do sleep 1; n=$((n + 1)); done
    if kill -0 $pid 2>/dev/null; then
        screencapture -x "$OUT/$name-screen.png" || true
        kill -9 $pid
        echo "still running after $n s: ended" >>"$OUT/$name.log"
    fi
    wait $pid; status=$?
    [ -f "${TMPDIR:-/tmp}/blender.crash.txt" ] && mv "${TMPDIR:-/tmp}/blender.crash.txt" "$OUT/$name.crash.txt"
    echo "== $name: exit $status after $n s"; tail -40 "$OUT/$name.log"
    if grep -q BLENDER-WINDOW-OK "$OUT/$name.log" && [ -s "$OUT/$name.png" ]; then
        echo "RESULT $name: window drawn" | tee -a "$OUT/results.txt"; return 0
    fi
    echo "RESULT $name: FAILED" | tee -a "$OUT/results.txt"; return 1
}

if [ "$BACKEND" = opengl ]; then
    try opengl-plain -- --gpu-backend opengl || true
    try opengl-software BLENDER_SOFTWAREGL=1 -- --gpu-backend opengl
else
    try metal-plain -- --debug-gpu || true
    # Blender's own signature makes dyld ignore DYLD_INSERT_LIBRARIES; a local one without the hardened runtime does not.
    xcrun clang -dynamiclib -arch arm64 -mmacosx-version-min=11.0 -fobjc-arc -O2 "$HERE/tier2.m" \
        -framework Foundation -framework Metal -o "$W/tier2.dylib" || exit 1
    codesign --force --sign - "$W/tier2.dylib" && codesign --force --sign - "$W/Blender.app" || exit 1
    try metal-tier2 DYLD_INSERT_LIBRARIES="$W/tier2.dylib" -- --debug-gpu
fi
