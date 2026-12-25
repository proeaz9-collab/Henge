// Loaded into Blender alone (DYLD_INSERT_LIBRARIES), inside macOS. Blender turns away any GPU whose
// argumentBuffersSupport is below tier 2, and macOS's paravirtual GPU driver answers tier 1. This answers
// tier 2 for this one process. It adds no feature: what the driver really lacks still fails.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

__attribute__((constructor)) static void answer_tier2(void) {
    unsetenv("DYLD_INSERT_LIBRARIES"); // not for the programs Blender starts
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            fprintf(stderr, "henge-tier2: no Metal device\n");
            return;
        }
        if (device.argumentBuffersSupport == MTLArgumentBuffersTier2) {
            fprintf(stderr, "henge-tier2: %s is tier 2 already\n", device.name.UTF8String);
            return;
        }
        Class cls = object_getClass(device);
        SEL sel = @selector(argumentBuffersSupport);
        Method method = class_getInstanceMethod(cls, sel);
        IMP answer = imp_implementationWithBlock(^MTLArgumentBuffersTier(id self) {
            (void)self;
            return MTLArgumentBuffersTier2;
        });
        class_replaceMethod(cls, sel, answer, method_getTypeEncoding(method));
        fprintf(stderr, "henge-tier2: %s now answers tier %d\n", device.name.UTF8String,
                (int)device.argumentBuffersSupport + 1);
    }
}
