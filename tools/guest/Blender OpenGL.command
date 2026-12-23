#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [[ -z "${BLENDER_BIN:-}" ]]; then
    for app in /Applications/Blender*3.6*.app "$HOME"/Applications/Blender*3.6*.app /Volumes/Blender*/Blender.app /Applications/Blender.app "$HOME"/Applications/Blender.app; do
        if [[ -x "$app/Contents/MacOS/Blender" ]]; then
            export BLENDER_BIN="$app/Contents/MacOS/Blender"
            break
        fi
    done
fi
exec bash ./henge-graphics blender opengl "$@"
