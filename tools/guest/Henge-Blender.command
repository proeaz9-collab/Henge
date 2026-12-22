#!/bin/bash
# Check the guest's Metal device, then render a small Cycles frame without a viewport.
set -euo pipefail
bin=${BLENDER_BIN:-/Applications/Blender.app/Contents/MacOS/Blender}
if [[ ! -x "$bin" ]]; then
    for app in /Volumes/*/Blender.app "$HOME"/Applications/Blender.app; do
        if [[ -x "$app/Contents/MacOS/Blender" ]]; then bin="$app/Contents/MacOS/Blender"; break; fi
    done
fi
[[ -x "$bin" ]] || { echo "Open the Blender DMG or copy Blender.app to Applications."; exit 1; }
out=$(mktemp -d "$HOME/Downloads/Henge-Blender.XXXXXXXX")
echo "Results: $out"
export HENGE_OUTPUT="$out"
if [[ -s "${TMPDIR:-/tmp}/blender.crash.txt" ]]; then
    cp "${TMPDIR:-/tmp}/blender.crash.txt" "$out/previous-crash.txt"
fi
cat > "$out/render.py" <<'PY'
import bpy, os, ctypes as c
print("Blender", bpy.app.version_string, flush=True)
try:
    metal = c.CDLL("/System/Library/Frameworks/Metal.framework/Metal")
    objc = c.CDLL("/usr/lib/libobjc.A.dylib")
    metal.MTLCreateSystemDefaultDevice.restype = c.c_void_p
    gpu = metal.MTLCreateSystemDefaultDevice()
    if not gpu:
        raise RuntimeError("No default Metal device")
    objc.sel_registerName.argtypes = [c.c_char_p]
    objc.sel_registerName.restype = c.c_void_p
    def query(name, result, *args):
        send = c.CFUNCTYPE(result, c.c_void_p, c.c_void_p, *([c.c_ulong] * len(args)))
        return send(("objc_msgSend", objc))(gpu, objc.sel_registerName(name), *args)
    tier = query(b"argumentBuffersSupport", c.c_ulong)
    print("Argument buffers tier:", {0: 1, 1: 2}.get(tier, "unknown"), flush=True)
    print("Mac2:", query(b"supportsFamily:", c.c_bool, 2002), flush=True)
    print("Barycentrics:", query(b"supportsShaderBarycentricCoordinates", c.c_bool), flush=True)
except Exception as error:
    print("Metal query failed:", error, flush=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 2
scene.cycles.use_denoising = False
scene.render.resolution_percentage = 100
scene.render.resolution_x, scene.render.resolution_y = 320, 180
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = os.path.join(os.environ["HENGE_OUTPUT"], "CPU.png")
bpy.ops.render.render(write_still=True)
PY
"$bin" --background --factory-startup --disable-autoexec --threads 2 --python-exit-code 1 --python "$out/render.py" 2>&1 | tee "$out/report.txt"
[[ -s "$out/CPU.png" ]] && open "$out/CPU.png"
