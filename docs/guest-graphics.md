# Vulkan and Blender in Henge

Henge replays the guest's Apple paravirtual GPU commands through Metal. The optional
guest launcher downloads Khronos MoltenVK 1.4.2 on first Vulkan use, verifies its
SHA-256 and installs it under ~/Library/Application Support/Henge/MoltenVK.
It selects the driver for the launched process only. The guest still needs a
working Metal device. This does not add graphics backends to a Blender build.

Copy both files from [tools/guest](../tools/guest) to the same folder in the
Apple Silicon macOS guest. Run the commands below in Terminal in that folder.

## Check the GPU

With Xcode Command Line Tools installed, run

```sh
bash henge-graphics check
```

The check links directly to MoltenVK, prints the device and API version and
verifies a 4 KiB GPU buffer fill. Passing this test does not establish shader,
window presentation or Blender compatibility. For an app that already has a
Vulkan loader and supports portability enumeration, run its executable directly.

```sh
bash henge-graphics run /path/to/program
```

## Diagnose Blender startup

Copy Blender.app from its disk image to Applications. Use a Blender release
compatible with your guest macOS version. Start with a background CPU test,
then try the graphical interface with factory settings and GPU logging.

```sh
bash henge-graphics blender cpu --python-expr 'print("Background startup OK")'
bash henge-graphics blender metal
bash henge-graphics blender vulkan
```

The CPU command limits render threads to two and requests Cycles CPU rendering.
It has no viewport. The Vulkan command checks the backend list in Blender's
help first. Many macOS builds support only Metal. A listed backend may still
fail if the loader or required GPU features are missing. Set BLENDER_BIN to
the full path of the executable for other installations.

The launcher prints a fresh log path under ~/Library/Logs/Henge for each run.
If background startup fails too, check the first error and Blender's crash
report before changing GPU settings. A thread waiting in IlmThread alone
does not identify the cause.

## Engine settings

Restart the virtual Mac after changing Settings → Performance → Engine settings.
For diagnostics try **Check a surface's pages → Every use** first, then
**Wait after each GPU batch** separately. Both can reduce throughput.
Leave batch waiting off for normal use. Reduce the surface pool budget to
limit retained mappings. The pipeline archive budget applies to disk space.
Shorter translation cache cleanup slices reduce the target duration of
individual pauses and longer gaps allow more guest work between them.
