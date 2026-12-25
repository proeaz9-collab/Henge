#!/bin/bash
# Blender 3.6 on the GPU, as an experiment: makes a copy of the app that is told the GPU's argument
# buffers are tier 2 (see blender-metal/tier2.c) and opens it with Metal. The original is not changed.
# Run in the guest: bash Blender-Metal.command (add --debug-gpu for a detailed, slower log)   Remove: delete "Blender36-Metal.app" in your
# Applications folder. Made by blender-metal/build.sh; needs no developer tools.
set -u
src=${BLENDER_APP:-}
if [ -z "$src" ]; then
    for app in /Applications/Blender36.app "/Applications/Blender 3.6.app" /Applications/Blender.app "$HOME/Applications/Blender36.app"; do
        [ "$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null | cut -c1-3)" = 3.6 ] && src=$app && break
    done
fi
[ -d "$src" ] || { echo "Не знайшов Blender 3.6 у Програмах."; exit 1; }
dst="$HOME/Applications/Blender36-Metal.app"
log="$HOME/Desktop/Blender-Metal.txt"
lib="$dst/Contents/Resources/henge-tier2.dylib"
ready="$HOME/Applications/.Blender36-Metal.ready"
sum=$(shasum -a 256 "$0" | cut -c1-64)
if [ ! -x "$dst/Contents/MacOS/Blender" ] || [ "$(cat "$ready" 2>/dev/null)" != "$sum" ]; then
    echo "Роблю копію $src (це може тривати кілька хвилин)..."
    mkdir -p "$HOME/Applications"
    rm -rf "$dst" "$ready"
    cp -cR "$src" "$dst" 2>/dev/null || { rm -rf "$dst"; cp -R "$src" "$dst"; } || { echo "Не вдалося скопіювати: перевірте вільне місце."; exit 1; }
    xattr -cr "$dst" 2>/dev/null
    sed -n '/^__TIER2__$/,$p' "$0" | sed 1d | base64 -D | gunzip > "$lib"
    [ -s "$lib" ] || { echo "Файл скрипта пошкоджений: завантажте його ще раз."; exit 1; }
    # Blender's own signature makes dyld ignore the library; a local one does not.
    codesign --force --sign - "$lib" && codesign --force --sign - "$dst" || { echo "Не вдалося підписати копію."; exit 1; }
    echo "$sum" > "$ready"
fi
crash="${TMPDIR:-/tmp}/blender.crash.txt"
rm -f "$crash"
echo "Запускаю Blender на відеочипі. Перший запуск може бути довгим."
{ sw_vers; sysctl -n hw.model; } > "$log" 2>&1
DYLD_INSERT_LIBRARIES="$lib" "$dst/Contents/MacOS/Blender" --gpu-backend metal "$@" 2>&1 | tee -a "$log"
code=${PIPESTATUS[0]}
{ echo "exit $code"; [ -f "$crash" ] && cat "$crash"; } >> "$log"
echo "Blender закрився (код $code). Звіт: $log"
exit "$code"
__TIER2__
