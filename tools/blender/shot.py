# Run inside Blender: once its window has been drawn, say so, save a picture of it and quit.
import os

import bpy
import gpu


def shot():
    window = bpy.context.window_manager.windows[0]
    with bpy.context.temp_override(window=window, screen=window.screen):
        bpy.ops.screen.screenshot(filepath=os.environ["SHOT"])
    print("BLENDER-WINDOW-OK", bpy.app.version_string, gpu.platform.renderer_get(), gpu.platform.backend_type_get(), flush=True)
    bpy.ops.wm.quit_blender()


bpy.app.timers.register(shot, first_interval=15)
