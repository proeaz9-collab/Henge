#!/bin/bash
# Exercise the guest launcher without macOS, network access or an installed Blender.
set -euo pipefail
launcher=$(cd "$(dirname "$0")/.." && pwd)/tools/guest/henge-graphics
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home with spaces" PATH="$tmp:$PATH" BLENDER_BIN="$tmp/Mock Blender"
printf '%s\n' '#!/bin/bash' 'if [[ $1 == -s ]]; then echo Darwin; else echo arm64; fi' > "$tmp/uname"
printf '%s\n' '#!/bin/bash' 'echo macOS' > "$tmp/sw_vers"
printf '%s\n' '#!/bin/bash' 'exit 99' > "$tmp/curl"
cat > "$BLENDER_BIN" <<'MOCK'
#!/bin/bash
case "$1" in
  --version) echo Blender ;;
  --help) echo "--gpu-backend metal ${BACKENDS:-}" ;;
  *) printf '%s\n' "$@" > "$HOME/args"
     echo "${BLENDER_SOFTWAREGL-unset}" > "$HOME/software"
     echo "${VK_DRIVER_FILES:-}" > "$HOME/icd" ;;
esac
MOCK
chmod +x "$tmp/uname" "$tmp/sw_vers" "$tmp/curl" "$BLENDER_BIN"
unset VK_DRIVER_FILES BACKENDS BLENDER_SOFTWAREGL
bash "$launcher" blender metal
grep -qx metal "$HOME/args"
bash "$launcher" blender cpu "my file.blend"
grep -qx -- --background "$HOME/args"
grep -qx 'my file.blend' "$HOME/args"
status=0
bash "$launcher" blender vulkan || status=$?
[[ $status == 1 ]]
driver="$HOME/Library/Application Support/Henge/MoltenVK/v1.4.2/MoltenVK/MoltenVK/dynamic/dylib/macOS"
mkdir -p "$driver"
touch "$driver/libMoltenVK.dylib" "$driver/MoltenVK_icd.json"
BACKENDS=vulkan bash "$launcher" blender vulkan
grep -qx vulkan "$HOME/args"
[[ $(cat "$HOME/icd") == "$driver/MoltenVK_icd.json" ]]
bash "$launcher" run bash -c '[[ "$VK_ICD_FILENAMES" == "$VK_DRIVER_FILES" && -f "$VK_DRIVER_FILES" ]]'

# Only use a GPU backend exposed by this specific Blender build.
status=0
BACKENDS="metal
  --debug-gpu
    OpenGL diagnostics" bash "$launcher" blender opengl || status=$?
[[ $status == 1 ]]
BACKENDS="'metal', 'opengl'." bash "$launcher" blender opengl "demo with spaces.blend"
grep -qx opengl "$HOME/args"
grep -qx 'demo with spaces.blend' "$HOME/args"
[[ ! -s "$HOME/icd" || -z "$(cat "$HOME/icd")" ]]

# Blender 3.6 on macOS uses getenv, so even a value of 0 forces software GL.
guest=$(dirname "$launcher")
export BACKENDS="'metal', 'opengl'."
bash "$guest/Blender Software OpenGL.command" "my scene.blend"
grep -qx 1 "$HOME/software"
grep -qx opengl "$HOME/args"
grep -qx 'my scene.blend' "$HOME/args"
bash "$guest/Blender OpenGL.command"
grep -qx unset "$HOME/software"
if BACKENDS=metal bash "$guest/Blender Software OpenGL.command"; then exit 1; fi
grep -qx unset "$HOME/software"

# Use isolated test paths with spaces. No macOS compiler or network is necessary.
pack="$tmp/Henge OpenGL"
mkdir -p "$pack/lib"
cp "$launcher" "$pack/"
touch "$pack/lib/libOSMesa.8.dylib"
cat > "$pack/henge-gl" <<'GL'
#!/bin/bash
echo "$1" >> "$HOME/order"
if [[ $1 == native ]]; then exit 1; fi
[[ -f "$HENGE_OSMESA" && $LP_NUM_THREADS == 2 && $GALLIUM_DRIVER == llvmpipe ]] || exit 2
[[ $2 == "file name.bmp" ]] || exit 3
GL
chmod +x "$pack/henge-gl"
unset GALLIUM_DRIVER LP_NUM_THREADS HENGE_OSMESA
bash "$pack/henge-graphics" opengl auto 'file name.bmp'
[[ $(cat "$HOME/order") == $'native\nmesa' ]]
bash "$pack/henge-graphics" opengl compat 'file name.bmp'
bash "$pack/henge-graphics" opengl run bash -c '[[ "$HENGE_OSMESA" == "$1" && -f "$1" && "$GALLIUM_DRIVER" == llvmpipe ]]' _ "$pack/lib/libOSMesa.8.dylib"
if bash "$pack/henge-graphics" opengl run; then exit 1; fi
if bash "$pack/henge-graphics" opengl unknown; then exit 1; fi
if bash "$pack/henge-graphics" opengl native; then exit 1; fi
