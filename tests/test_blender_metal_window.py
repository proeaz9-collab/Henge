"""Check that Blender really draws a window on the CI runner's virtual GPU."""

import os
from pathlib import Path
import traceback

import bpy
import gpu


def check_window():
    try:
        if bpy.app.background:
            raise RuntimeError("Blender started in background mode")
        backend = gpu.platform.backend_type_get()
        if backend != "METAL":
            raise RuntimeError(f"Blender selected {backend}")
        window = next(iter(bpy.context.window_manager.windows), None)
        if window is None:
            raise RuntimeError("Blender has no window")

        output = Path(os.environ["BLENDER_TEST_SCREENSHOT"])
        with bpy.context.temp_override(window=window):
            if bpy.ops.screen.screenshot(filepath=str(output)) != {"FINISHED"}:
                raise RuntimeError("Blender could not capture its window")

        image = bpy.data.images.load(str(output), check_existing=False)
        width, height = image.size
        pixels = image.pixels[:]
        stride = max(1, width * height // 512) * 4
        colors = {tuple(round(channel, 2) for channel in pixels[i:i + 3])
                  for i in range(0, len(pixels), stride)}
        if width < 300 or height < 300 or len(colors) < 8:
            raise RuntimeError(f"Unexpected window pixels: {width}x{height}, {len(colors)} colors")
        print(f"Blender {bpy.app.version_string} drew a {width}x{height} Metal window on {gpu.platform.renderer_get()}",
              flush=True)
        bpy.ops.wm.quit_blender()
    except Exception:
        traceback.print_exc()
        os._exit(1)


bpy.app.timers.register(check_window, first_interval=5.0)
