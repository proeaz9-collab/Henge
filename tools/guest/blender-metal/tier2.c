/* Loaded into one copy of Blender 3.6 (DYLD_INSERT_LIBRARIES), inside macOS. Blender turns away a GPU
   whose argumentBuffersSupport is below tier 2, and macOS's paravirtual GPU driver answers tier 1. This
   answers tier 2 in that process alone. It adds no feature: what the driver really lacks still fails.
   Plain C on the Objective-C runtime, so it builds without Apple's SDK:
     zig cc -target aarch64-macos.13.0 -shared -Os -o tier2.dylib tier2.c */
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

static unsigned long tier2(void *self, void *sel) {
    (void)self, (void)sel;
    return 1; /* MTLArgumentBuffersTier2 */
}

__attribute__((constructor)) static void answer_tier2(void) {
    unsetenv("DYLD_INSERT_LIBRARIES"); /* not for the programs Blender starts */
    setvbuf(stdout, NULL, _IOLBF, 0); /* the log keeps the last lines if it crashes */
    void *metal = dlopen("/System/Library/Frameworks/Metal.framework/Metal", RTLD_LAZY);
    void *objc = dlopen("/usr/lib/libobjc.A.dylib", RTLD_LAZY);
    if (!metal || !objc) {
        fprintf(stderr, "henge-tier2: Metal is not here\n");
        return;
    }
    void *(*create)(void) = (void *(*)(void))dlsym(metal, "MTLCreateSystemDefaultDevice");
    void *(*get_class)(void *) = (void *(*)(void *))dlsym(objc, "object_getClass");
    void *(*get_sel)(const char *) = (void *(*)(const char *))dlsym(objc, "sel_registerName");
    void *(*replace)(void *, void *, void *, const char *) =
        (void *(*)(void *, void *, void *, const char *))dlsym(objc, "class_replaceMethod");
    void *send = dlsym(objc, "objc_msgSend");
    if (!create || !get_class || !get_sel || !replace || !send) {
        fprintf(stderr, "henge-tier2: the runtime is not what was expected\n");
        return;
    }
    void *device = create();
    if (!device) {
        fprintf(stderr, "henge-tier2: no Metal device\n");
        return;
    }
    void *sel = get_sel("argumentBuffersSupport");
    unsigned long (*ask)(void *, void *) = (unsigned long (*)(void *, void *))send;
    unsigned long was = ask(device, sel);
    if (was == 0) replace(get_class(device), sel, (void *)tier2, "Q16@0:8");
    fprintf(stderr, "henge-tier2: the driver says tier %lu, Blender is told tier %lu\n", was + 1, ask(device, sel) + 1);
}
