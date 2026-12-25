// What Apple's paravirtual GPU driver writes for the host about a texture: finds each texture's record in this
// process's memory by its unusual size, and prints the bytes around it.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
static void scan(uint32_t w, uint32_t h, const char *name) {
    uint32_t want[2] = {w, h};
    mach_vm_address_t a = 0; int hits = 0;
    for (;;) {
        mach_vm_size_t n = 0; natural_t depth = 64; vm_region_submap_info_data_64_t i; mach_msg_type_number_t c = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (mach_vm_region_recurse(mach_task_self(), &a, &n, &depth, (vm_region_recurse_info_t)&i, &c)) break;
        if (i.is_submap) { depth++; a += n; continue; }
        if ((i.protection & 3) == 3 && n < (1ull << 30)) {
            for (mach_vm_size_t o = 0; o < n; o += 1 << 20) {
                mach_vm_size_t len = MIN(n - o, (1u << 20) + 64), got = 0;
                static uint8_t buf[(1 << 20) + 64];
                if (mach_vm_read_overwrite(mach_task_self(), a + o, len, (mach_vm_address_t)buf, &got)) continue;
                for (uint8_t *p = buf; (p = memmem(p, buf + got - p, want, 8)); p++) {
                    mach_vm_address_t at = a + o + (p - buf);
                    if (at >= (mach_vm_address_t)buf && at < (mach_vm_address_t)buf + sizeof buf) continue;
                    if (hits++ >= 12) break;
                    uint8_t d[256]; mach_vm_size_t g = 0;
                    if (mach_vm_read_overwrite(mach_task_self(), at - 176, 256, (mach_vm_address_t)d, &g)) continue;
                    printf("%s hit %d at %llx tag %u\n", name, hits, at, i.user_tag);
                    for (int k = 0; k < 256; k += 32) { printf("  %+4d:", k - 176); for (int j = 0; j < 32; j++) printf("%s%02x", j % 4 ? "" : " ", d[k + j]); printf("\n"); }
                }
            }
        }
        a += n;
    }
    printf("%s: %d hits\n\n", name, hits);
}
int main(void) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    printf("device %s, %s\n", dev.name.UTF8String, NSProcessInfo.processInfo.operatingSystemVersionString.UTF8String);
    id<MTLCommandQueue> q = [dev newCommandQueue];
    struct { MTLPixelFormat f; uint32_t w, h, mips, usage; const char *n; } t[] = {
        {MTLPixelFormatRGBA8Unorm, 1237, 771, 1, 0x15, "rgba8"}, {MTLPixelFormatDepth32Float, 1239, 773, 1, 0x15, "d32"},
        {MTLPixelFormatDepth32Float_Stencil8, 1241, 777, 1, 0x15, "d32s8 usage 0x15"}, {MTLPixelFormatDepth32Float_Stencil8, 1243, 779, 1, 0x5, "d32s8 usage 5"},
        {MTLPixelFormatStencil8, 1247, 781, 1, 0x5, "s8"}, {MTLPixelFormatDepth32Float_Stencil8, 1249, 783, 3, 0x5, "d32s8 3 mips"}};
    NSMutableArray *keep = [NSMutableArray new];
    for (int k = 0; k < 6; k++) {
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:t[k].f width:t[k].w height:t[k].h mipmapped:NO];
        d.usage = t[k].usage; d.storageMode = MTLStorageModePrivate; d.mipmapLevelCount = t[k].mips;
        id<MTLTexture> x = [dev newTextureWithDescriptor:d];
        [keep addObject:x];
        MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor];
        BOOL dep = t[k].f == MTLPixelFormatDepth32Float || t[k].f == MTLPixelFormatDepth32Float_Stencil8;
        BOOL st = t[k].f == MTLPixelFormatStencil8 || t[k].f == MTLPixelFormatDepth32Float_Stencil8;
        if (dep) p.depthAttachment.texture = x, p.depthAttachment.loadAction = MTLLoadActionClear, p.depthAttachment.storeAction = MTLStoreActionStore;
        if (st) p.stencilAttachment.texture = x, p.stencilAttachment.loadAction = MTLLoadActionClear, p.stencilAttachment.storeAction = MTLStoreActionStore;
        if (!dep && !st) p.colorAttachments[0].texture = x, p.colorAttachments[0].loadAction = MTLLoadActionClear, p.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLCommandBuffer> cb = [q commandBuffer];
        [[cb renderCommandEncoderWithDescriptor:p] endEncoding];
        [cb commit]; [cb waitUntilCompleted];
        printf("%s: status %lu allocated %lu\n", t[k].n, (unsigned long)cb.status, (unsigned long)x.allocatedSize);
        scan(t[k].w, t[k].h, t[k].n);
    }
    return 0;
}
