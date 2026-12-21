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
     echo "${VK_DRIVER_FILES:-}" > "$HOME/icd" ;;
esac
MOCK
chmod +x "$tmp/uname" "$tmp/sw_vers" "$tmp/curl" "$BLENDER_BIN"
unset VK_DRIVER_FILES BACKENDS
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
