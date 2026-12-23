# OpenGL, Vulkan and Blender in Henge

Henge replays the guest's Apple paravirtual GPU commands through Metal. The optional
guest launcher downloads Khronos MoltenVK 1.4.2 on first Vulkan use, verifies its
SHA-256 and installs it under ~/Library/Application Support/Henge/MoltenVK.
It selects the driver for the launched process only. The guest still needs a
working Metal device. This does not add graphics backends to a Blender build.

## Desktop OpenGL in the Mac

On Ventura, unpack the complete **Henge OpenGL** folder in the guest. Double-click
**OpenGL.command**. See `~/Downloads/Henge-OpenGL.*/report.txt` for the actual
driver, OpenGL and GLSL versions. Each passing profile rendered a GLSL gradient
to an RGBA8 texture and checked all 153,600 pixels. The example shader produces
a small preview. This checks offscreen rendering only.

The standalone arm64 ZIP includes the executable, headers, libraries, licenses
and example. No Xcode installation is needed to run it. The iOS app ships the
native utility and launchers with Guest Tools. To use those buttons, open
Terminal in the guest, select the U.S. keyboard and go to **Details → Helper**.
Set up or update Guest Tools. With Terminal focused, **Test OpenGL** types and
runs the check. For Mesa from that button, run **Install Mesa.command** from
the standalone folder once. That optional step verifies and tests a private
copy under `~/Library/Application Support/Henge/OpenGL/lib`. It does not overwrite
an existing runtime. The standalone folder works without installation.

- **native** uses Apple OpenGL.framework and tries 4.1 and 3.2 core contexts.
- **mesa** requests an OSMesa core context. **compat** requests compatibility.
  Mesa 25.0.5 uses CPU rendering through llvmpipe with two threads by default.
  Set `GALLIUM_DRIVER=softpipe` to avoid the LLVM JIT if necessary.
- **auto** tries the native renderer first, then Mesa on failure. The fallback
  applies to the Henge shader tool. Each driver runs in a separate process.
- **run** sets a process-local search path for clients that explicitly use
  OSMesa. `HENGE_OSMESA` holds the absolute library path. The included
  `example.c` illustrates linking a client. Apple CGL and NSOpenGL applications
  still use the system driver. Henge does not redirect their calls into Mesa.

From the extracted folder in Terminal:

```sh
bash henge-graphics opengl auto
bash henge-graphics opengl mesa result.bmp example.frag
bash henge-graphics opengl compat
bash henge-graphics opengl run /path/to/osmesa-client
```

To build the standalone package from the repository on macOS, install Python
3.12+ with `zstandard`, then run the following commands. The packager fetches
the pinned conda-forge osx-arm64 archives and verifies each SHA-256.

```sh
make build/henge-gl
python3 tools/package_guest_opengl.py --binary build/henge-gl --output build/Henge-OpenGL-arm64.zip
```

On Linux with libOSMesa.so.8 installed, `bash tests/test_guest_opengl.sh`
runs the same shader tests. This does not test the Apple driver.

## Check Vulkan

Use `tools/guest/henge-graphics` and `tools/guest/vulkan-check.c` from the same
folder in the Apple Silicon macOS guest.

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
bash henge-graphics blender opengl
bash henge-graphics blender vulkan
```

**Blender OpenGL.command** and the **Start Blender with OpenGL** button use
the program’s own OpenGL backend and the guest’s native Apple driver. They
prefer an app named `Blender 3.6.app` and check the backend list first.
[Blender 4.0 removed OpenGL on macOS](https://developer.blender.org/docs/release_notes/4.0/).
Installing Mesa cannot add the missing backend to a Metal-only Blender build.

If the accelerated context fails, quit Blender and try **Blender Software OpenGL.command**.
[Blender 3.6's Cocoa backend](https://github.com/blender/blender/blob/v3.6.23/intern/ghost/intern/GHOST_ContextCGL.mm)
checks for `BLENDER_SOFTWAREGL` and requests Apple's generic float renderer for
this launch. This can be slower and still depends on macOS providing a compatible
context and presenting the window. Neither Blender launcher needs the Mesa package.
Logs are written under `~/Library/Logs/Henge`.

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
