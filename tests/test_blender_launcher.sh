#!/bin/bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/guest" TMPDIR="$tmp" PATH="$tmp:$PATH" BLENDER_BIN="$tmp/Test Blender"
export PROJECT="$HOME/My Project.blend"
mkdir -p "$HOME/Downloads"
touch "$PROJECT"
cp "$root/tools/guest/Start-Henge-Blender.command" "$tmp/start"
cat > "$tmp/Henge-Tier2" <<'MOCK'
#!/bin/bash
echo "GPU | Tier ${TIER:-1} | Mac2 1 | Barycentrics 1"
[[ ${TIER:-1} == 2 ]] || exit 2
echo 'PASS: nested argument buffers'
MOCK
cat > "$tmp/osascript" <<'MOCK'
#!/bin/bash
case "$*" in
    *choose*) echo "$PROJECT";;
    *dialog*) echo Blender;;
    *) cat >/dev/null; echo "${CPU_CHOICE:-Куб}";;
esac
MOCK
cat > "$BLENDER_BIN" <<'MOCK'
#!/bin/bash
printf '%s\n' "$@" >> "$HOME/args"
if [[ $1 != --background ]]; then exit "${GUI_STATUS:-0}"; fi
python3 -m py_compile "$HENGE_OUTPUT/render.py" || exit 1
echo test > "$HENGE_OUTPUT/CPU.png"
MOCK
echo '#!/bin/bash' > "$tmp/sw_vers"
printf '%s\n' '#!/bin/bash' 'test -s "$1"' > "$tmp/open"
chmod +x "$tmp/"{osascript,open,sw_vers,Henge-Tier2} "$BLENDER_BIN"
bash "$tmp/start"
grep -qx -- --background "$HOME/args"
! grep -qx metal "$HOME/args"
: > "$HOME/args"
TIER=2 bash "$tmp/start"
grep -qx metal "$HOME/args"
! grep -qx -- --background "$HOME/args"
: > "$HOME/args"
TIER=2 GUI_STATUS=139 CPU_CHOICE="Файл .blend" bash "$tmp/start"
grep -qx metal "$HOME/args"
grep -qx -- --background "$HOME/args"
grep -Fxq "$PROJECT" "$HOME/args"
grep -qx -- --disable-autoexec "$HOME/args"
