#!/bin/bash
# Run by double-click in macOS. Keep the report even if the driver exits.
set -eu
cd "$(dirname "$0")"
mkdir -p "$HOME/Downloads"
out=$(mktemp -d "$HOME/Downloads/Henge-OpenGL.XXXXXXXX")
echo "Results: $out"
exec > >(tee "$out/report.txt") 2>&1
sw_vers
ok=0
for backend in native mesa compat; do
    if [[ "$backend" != native && ! -f lib/libOSMesa.8.dylib && ! -f "$HOME/Library/Application Support/Henge/OpenGL/lib/libOSMesa.8.dylib" && -z "${HENGE_OSMESA:-}" ]]; then
        echo "Optional Mesa package is absent."
        break
    fi
    echo "=== $backend ==="
    if bash ./henge-graphics opengl "$backend" "$out/$backend.bmp"; then
        ok=1
        if [[ ! -s "$out/preview.bmp" ]]; then
            if bash ./henge-graphics opengl "$backend" "$out/preview.bmp" "$PWD/example.frag"; then
                open "$out/preview.bmp" || true
            fi
        fi
    else
        echo "FAILED: $backend"
    fi
done
echo "Report: $out/report.txt"
exit $((1-ok))
