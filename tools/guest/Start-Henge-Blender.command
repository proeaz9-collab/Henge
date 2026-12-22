#!/bin/bash
# Keep this launcher beside the compiled Henge-Tier2 guest test.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d "$HOME/Downloads/Henge-Blender.XXXXXXXX")
echo "Results: $out"
export HENGE_OUTPUT="$out"
crash="${TMPDIR:-/tmp}/blender.crash.txt"
if [[ -s "$crash" ]]; then cp "$crash" "$out/previous-crash.txt"; fi
sw_vers > "$out/system.txt"
probe=0
if [[ -x "$here/Henge-Tier2" ]]; then
    "$here/Henge-Tier2" > "$out/metal.txt" 2>&1 || probe=$?
    cat "$out/metal.txt"
else
    echo "Henge-Tier2 missing or not executable." | tee "$out/metal.txt"
    probe=1
fi
bin=${BLENDER_BIN:-/Applications/Blender.app/Contents/MacOS/Blender}
if [[ ! -x "$bin" ]]; then
    for app in "$HOME"/Applications/Blender.app /Volumes/*/Blender.app; do
        if [[ -x "$app/Contents/MacOS/Blender" ]]; then bin="$app/Contents/MacOS/Blender"; break; fi
    done
fi
if [[ ! -x "$bin" ]]; then
    echo "Відкрий образ Blender.dmg або скопіюй Blender.app у Програми."
    open "$out"
    exit 1
fi
# The Metal test and Blender have separate requirements. Never infer support
# from an exit code alone or force a device tier via environment variables.
can_try=no
if [[ $probe == 0 ]] && grep -Fq 'Tier 2 | Mac2 1 | Barycentrics 1' "$out/metal.txt" &&
   grep -Fq 'PASS: nested argument buffers' "$out/metal.txt"; then
    can_try=yes
fi
pick_cpu() {
    osascript <<'OSA'
button returned of (display dialog "Рендер одного кадру через Cycles на CPU. Результат збережеться у Викачаному. Проєкт не зміниться." buttons {"Скасувати", "Куб", "Файл .blend"} default button "Файл .blend" cancel button "Скасувати")
OSA
}
if [[ $can_try == yes ]]; then
    choice=$(osascript -e 'button returned of (display dialog "Тест Metal Tier 2 пройдено. Спробувати запустити Blender?" buttons {"Скасувати", "CPU", "Blender"} default button "Blender" cancel button "Скасувати")') || exit 0
    if [[ "$choice" == Blender ]]; then
        status=0
        "$bin" --factory-startup --disable-autoexec --gpu-backend metal --debug-gpu 2>&1 | tee "$out/startup.txt" || status=$?
        if [[ $status == 0 ]]; then exit 0; fi
        echo "Blender exit $status" | tee -a "$out/startup.txt"
        if [[ -s "$crash" ]]; then cp "$crash" "$out/after-launch-crash.txt"; fi
    fi
else
    echo "Підтримку Metal для інтерфейсу Blender не підтверджено. Доступний режим CPU."
fi
choice=$(pick_cpu) || exit 0
project=()
if [[ "$choice" == "Файл .blend" ]]; then
    path=$(osascript -e 'POSIX path of (choose file with prompt "Вибери проєкт Blender" of type {"blend"})') || exit 0
    [[ -f "$path" && "$path" == *.[bB][lL][eE][nN][dD] ]] || { echo "Потрібен файл .blend"; exit 1; }
    project=("$path")
elif [[ "$choice" != Куб ]]; then
    exit 0
fi
cat > "$out/render.py" <<'PY'
import bpy, os
scene = bpy.context.scene
if scene.camera is None:
    raise RuntimeError("У сцені немає активної камери.")
scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = 4
scene.cycles.use_denoising = False
scene.render.use_compositing = False
scene.render.use_sequencer = False
scene.render.use_multiview = False
scene.render.use_border = False
size = max(scene.render.resolution_x, scene.render.resolution_y)
scene.render.resolution_percentage = 100
if size > 960:
    scene.render.resolution_x = max(4, round(scene.render.resolution_x * 960 / size))
    scene.render.resolution_y = max(4, round(scene.render.resolution_y * 960 / size))
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = os.path.join(os.environ["HENGE_OUTPUT"], "CPU.png")
bpy.ops.render.render(write_still=True)
PY
status=0
"$bin" --background --factory-startup --disable-autoexec ${project[@]+"${project[@]}"} --threads 2 \
    --python-exit-code 1 --python "$out/render.py" -- --cycles-device CPU 2>&1 | tee "$out/render.txt" || status=$?
if [[ $status == 0 && -s "$out/CPU.png" ]]; then
    open "$out/CPU.png"
else
    if [[ -s "$crash" ]]; then cp "$crash" "$out/after-render-crash.txt"; fi
    echo "Рендер не вдався. Переглянь render.txt."
    open "$out"
    exit 1
fi
