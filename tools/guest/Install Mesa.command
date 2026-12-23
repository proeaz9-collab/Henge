#!/bin/bash
# Optional installation for Henge Guest Tools. Only writes inside this user's Library.
set -euo pipefail
cd "$(dirname "$0")"
root="$HOME/Library/Application Support/Henge/OpenGL"
mkdir -p "$root"
if [[ -e "$root/lib" || -L "$root/lib" ]]; then
    echo "There is already a runtime at $root/lib. No files changed."
    exit 1
fi
stage=$(mktemp -d "$root/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
# The archive includes a manifest for the dylibs. Check before and after copying.
shasum -a 256 -c runtime.sha256
mkdir "$stage/lib"
cp lib/*.dylib "$stage/lib/"
(cd "$stage" && shasum -a 256 -c -) < runtime.sha256
HENGE_OSMESA="$stage/lib/libOSMesa.8.dylib" bash ./henge-graphics opengl mesa
mv "$stage/lib" "$root/lib"
echo "Mesa is ready for Henge Guest Tools in $root/lib."
