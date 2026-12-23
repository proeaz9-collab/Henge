#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HENGE_OSMESA=${HENGE_OSMESA:-libOSMesa.so.8}
export LP_NUM_THREADS=2
cc -O2 -std=c11 -Wall -Wextra -Werror tools/guest/henge-gl.c -ldl -o "$tmp/gl"
"$tmp/gl" mesa "$tmp/core.bmp"
"$tmp/gl" compat "$tmp/compat.bmp"
cmp "$tmp/core.bmp" "$tmp/compat.bmp"
"$tmp/gl" mesa "$tmp/demo.bmp" tools/guest/example.frag
if cmp -s "$tmp/demo.bmp" "$tmp/core.bmp"; then exit 1; fi
printf 'invalid shader' > "$tmp/bad.frag"
if "$tmp/gl" mesa "$tmp/bad.bmp" "$tmp/bad.frag"; then exit 1; fi
[[ ! -e "$tmp/bad.bmp" ]]
if HENGE_OSMESA="$tmp/none" "$tmp/gl" mesa; then exit 1; fi
