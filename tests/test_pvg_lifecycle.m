#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include "pvg_lite.h"
#include "vmapple.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "metal_tier2_shader.h"

/* Exercise real Metal command completion while the guest board is destroyed.
   Empty execs avoid simulator limitations on guest buffer-backed textures. */
static HvMachine machine;
static HvCpu cpus[2];
static HvVmapple board;

typedef struct {
    const uint8_t *p;
    uint32_t size;
} ReplayRecord;

/* The test uses its replay-owned Metal objects for residency after draining
   the worker. The shader receives only the three values returned to the guest. */
@protocol PvgTestReplay
- (id)get:(uint32_t)ref task:(uint32_t)task;
- (void)render:(id<MTLRenderCommandEncoder>)encoder tag:(uint32_t)tag rec:(ReplayRecord)record task:(uint32_t)task;
- (void)compute:(id<MTLComputeCommandEncoder>)encoder tag:(uint32_t)tag rec:(ReplayRecord)record task:(uint32_t)task;
@end

@interface ResidencyRecordingEncoder : NSObject
@property (nonatomic, copy) NSArray<id<MTLHeap>> *heaps;
@property (nonatomic) MTLRenderStages stages;
@property (nonatomic, copy) NSArray<id<MTLResource>> *resources;
@property (nonatomic) MTLResourceUsage usage;
@end

@implementation ResidencyRecordingEncoder
- (void)useHeaps:(const id<MTLHeap> [])heaps count:(NSUInteger)count {
    self.heaps = [NSArray arrayWithObjects:heaps count:count];
}

- (void)useHeaps:(const id<MTLHeap> [])heaps count:(NSUInteger)count stages:(MTLRenderStages)stages {
    [self useHeaps:heaps count:count];
    self.stages = stages;
}

- (void)useResources:(const id<MTLResource> [])resources count:(NSUInteger)count usage:(MTLResourceUsage)usage {
    self.resources = [NSArray arrayWithObjects:resources count:count];
    self.usage = usage;
}
@end

static int test_packed_render_heaps(id<PvgTestReplay> replay, uint32_t task) {
    const struct __attribute__((packed)) {
        uint32_t count;
        uint16_t stages;
        uint32_t refs[2];
        uint8_t padding[2];
    } command = {2, MTLRenderStageFragment, {5, 6}, {0xcc, 0xdd}};
    id<MTLHeap> first = [replay get:5 task:task], second = [replay get:6 task:task];
    if (!first || !second || first == second) return 1;

    ResidencyRecordingEncoder *encoder = [ResidencyRecordingEncoder new];
    id<MTLRenderCommandEncoder> render = (id<MTLRenderCommandEncoder>)encoder;
    const uint8_t *bytes = (const uint8_t *)&command;
    [replay render:render tag:27 rec:(ReplayRecord){bytes, sizeof command - 3} task:task];
    if (encoder.heaps) return 1;
    [replay render:render tag:27 rec:(ReplayRecord){bytes, sizeof command} task:task];
    if (encoder.stages != MTLRenderStageFragment || ![encoder.heaps isEqualToArray:@[first, second]]) {
        fprintf(stderr, "Metal replay did not declare both packed fragment heap references\n");
        return 1;
    }
    puts("Metal replay declared both packed fragment heap references");
    return 0;
}

static int test_compute_residency(id<PvgTestReplay> replay, uint32_t task) {
    ResidencyRecordingEncoder *recording = [ResidencyRecordingEncoder new];
    id<MTLComputeCommandEncoder> encoder = (id<MTLComputeCommandEncoder>)recording;
    const uint32_t heaps[] = {2, 5, 6};
    const uint32_t resources[] = {2, MTLResourceUsageRead, 1, 4};
    [replay compute:encoder tag:134 rec:(ReplayRecord){(const uint8_t *)heaps, sizeof heaps} task:task];
    [replay compute:encoder tag:135 rec:(ReplayRecord){(const uint8_t *)resources, sizeof resources} task:task];
    if (recording.usage != MTLResourceUsageRead ||
        ![recording.heaps isEqualToArray:@[[replay get:5 task:task], [replay get:6 task:task]]] ||
        ![recording.resources isEqualToArray:@[[replay get:1 task:task], [replay get:4 task:task]]]) {
        fprintf(stderr, "Metal replay did not declare compute heap and resource residency\n");
        return 1;
    }
    puts("Metal replay declared both compute heaps and both compute resources");
    return 0;
}

static int test_gpu_resource_replies(HvPvgMetal *metal, uint32_t task,
                                     const uint64_t handles[3], const uint8_t *guest_result) {
    id<PvgTestReplay> replay = (__bridge id<PvgTestReplay>)metal;
    id<MTLBuffer> result = [replay get:1 task:task];
    id<MTLTexture> image = [replay get:4 task:task];
    id<MTLDevice> device = result.device;
    if (!result || !image || device.argumentBuffersSupport != MTLArgumentBuffersTier2) return 1;

    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion2_3;
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:hv_metal_tier2_source options:options error:&error];
    id<MTLFunction> function = [library newFunctionWithName:@"write_result"];
    if (!function) {
        fprintf(stderr, "Metal reply test shader: %s\n", error.localizedDescription.UTF8String ?: "missing function");
        return 1;
    }
    id<MTLComputePipelineState> state = [device newComputePipelineStateWithFunction:function error:&error];
    if (!state) {
        fprintf(stderr, "Metal reply test pipeline: %s\n", error.localizedDescription.UTF8String ?: "unavailable");
        return 1;
    }

    const uint8_t pixels[256] = {0, 255};
    id<MTLBuffer> upload = [device newBufferWithBytes:pixels length:sizeof pixels options:MTLResourceStorageModeShared];
    id<MTLBuffer> arguments = [device newBufferWithBytes:handles length:3 * sizeof *handles options:MTLResourceStorageModeShared];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!upload || !arguments || !command) return 1;

    id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
    if (!blit) return 1;
    [blit copyFromBuffer:upload sourceOffset:0 sourceBytesPerRow:sizeof pixels sourceBytesPerImage:sizeof pixels
              sourceSize:MTLSizeMake(2, 1, 1) toTexture:image destinationSlice:0 destinationLevel:0
       destinationOrigin:MTLOriginMake(0, 0, 0)];
    [blit endEncoding];

    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:state];
    [encoder setBuffer:arguments offset:0 atIndex:0];
    const uint32_t write_resources[] = {1, MTLResourceUsageWrite, 1};
    const uint32_t read_resources[] = {1, MTLResourceUsageRead, 4};
    [replay compute:encoder tag:135 rec:(ReplayRecord){(const uint8_t *)write_resources, sizeof write_resources} task:task];
    [replay compute:encoder tag:135 rec:(ReplayRecord){(const uint8_t *)read_resources, sizeof read_resources} task:task];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [encoder endEncoding];
    [command commit];
    [command waitUntilCompleted];

    if (command.status != MTLCommandBufferStatusCompleted) {
        fprintf(stderr, "Metal reply test dispatch: %s\n", command.error.localizedDescription.UTF8String ?: "failed");
        return 1;
    }
    uint32_t word;
    memcpy(&word, guest_result, sizeof word);
    if (word != HV_METAL_TIER2_EXPECTED_WORD) {
        fprintf(stderr, "Metal reply test expected %08x in guest RAM, received %08x\n", HV_METAL_TIER2_EXPECTED_WORD, word);
        return 1;
    }
    puts("Metal 2.3 shader consumed Henge's resource replies and wrote the expected value to guest RAM");
    return 0;
}

static int test_resource_replies(HvPvgMetal *metal) {
    enum { page_size = 0x4000, task = 7, channel = 2, stamp = 65 };
    uint64_t fifo_pa = VMAPPLE_MEM + 0x100000;
    uint32_t fifo_page = (uint32_t)(fifo_pa / page_size);
    uint8_t *ram = hv_phys_ptr(&machine, fifo_pa, 8 * page_size);
    if (!ram) return 1;
    memset(ram, 0, 8 * page_size);

    /* Physical pages 0 and 1 hold the FIFO, 2 the task root, 3 the leaf table,
       4 the object list, 5 the command stream and object records, 6 and 7 the buffers. */
    const uint32_t define_task[] = {0x38, 28, 1, task << 1, 0, 0, fifo_page + 2};
    memcpy(ram + page_size, define_task, sizeof define_task);
    const uint32_t task_root[] = {fifo_page + 3, 1};
    memcpy(ram + 2 * page_size, task_root, sizeof task_root);
    const uint32_t leaf[] = {0, fifo_page + 4, fifo_page + 5, fifo_page + 6, fifo_page + 7};
    memcpy(ram + 3 * page_size, leaf, sizeof leaf);
    if (hv_phys_write(&machine, VMAPPLE_GFX + 0x1030, &fifo_page, 4)) return 1;
    uint32_t reg_value = 2 * page_size;
    if (hv_phys_write(&machine, VMAPPLE_GFX + 0x1004, &reg_value, 4)) return 1;
    reg_value = page_size;
    if (hv_phys_write(&machine, VMAPPLE_GFX + 0x1010, &reg_value, 4)) return 1;
    reg_value = sizeof define_task;
    if (hv_phys_write(&machine, VMAPPLE_GFX + 0x1008, &reg_value, 4)) return 1;

    /* Use the legacy object-list offset and exec format. Put the texture and
       sampler ID replies just before the final eight-byte GPU address reply. */
    const uint32_t sampler[] = {3, 28, 3, 0x80000005, 1, 0, 0x447a0000};
    const uint32_t texture[] = {0x14, 36, 4,
                                MTLTextureType2D | (MTLTextureUsageShaderRead << 8) | (MTLPixelFormatR8Unorm << 16),
                                2, 1, 1, 0x00010001, 1};
    const uint32_t objects[] = {0, 0, 0,
                                1 | (16 << 8), 2 * page_size + 0x100, 0,
                                1 | (16 << 8), 2 * page_size + 0x110, 0,
                                7 | (sizeof sampler << 8), 2 * page_size + 0x120, 0,
                                9 | (sizeof texture << 8), 2 * page_size + 0x140, 0,
                                13 | (13 << 8), 2 * page_size + 0x180, 0,
                                13 | (13 << 8), 2 * page_size + 0x180, 0};
    memcpy(ram + 4 * page_size, objects, sizeof objects);
    const uint32_t buffers[] = {page_size, 0, 3, 0, page_size, 0, 4, 0};
    memcpy(ram + 5 * page_size + 0x100, buffers, sizeof buffers);
    memcpy(ram + 5 * page_size + 0x120, sampler, sizeof sampler);
    memcpy(ram + 5 * page_size + 0x140, texture, sizeof texture);
    const uint32_t heap[] = {0, 4 * page_size, 0, 0};
    memcpy(ram + 5 * page_size + 0x180, heap, 13);
    const uint32_t info[] = {72, 4,
                             462, 24, 4, 2, page_size - 40, 0,
                             464, 24, 3, 2, page_size - 24, 0,
                             461, 24, 1, 2, page_size - 8, 0};
    memcpy(ram + 5 * page_size, info, sizeof info);

    const uint32_t exec[] = {0x37, 40, stamp, task, 0, 1, 2 * page_size, 0, sizeof info, 0};
    uint32_t *command = malloc(sizeof exec);
    if (!command) return 1;
    memcpy(command, exec, sizeof exec);
    hv_pvg_metal_submit(metal, board.pvg, channel, command, sizeof exec);
    hv_pvg_metal_quiesce(metal);

    uint64_t address, sampler_id, texture_id;
    uint32_t completed;
    memcpy(&address, ram + 8 * page_size - sizeof address, sizeof address);
    memcpy(&sampler_id, ram + 8 * page_size - 24, sizeof sampler_id);
    memcpy(&texture_id, ram + 8 * page_size - 40, sizeof texture_id);
    memcpy(&completed, ram + channel * 4, sizeof completed);
    if (!address || !sampler_id || !texture_id || completed != stamp) {
        fprintf(stderr, "Metal resource replies: buffer %s, sampler %s, texture %s, completion %u\n",
                address ? "ok" : "missing", sampler_id ? "ok" : "missing", texture_id ? "ok" : "missing", completed);
        return 1;
    }
    puts("Metal replay returned the texture ID, sampler ID, and GPU buffer address to the guest");
    id<PvgTestReplay> replay = (__bridge id<PvgTestReplay>)metal;
    if (test_packed_render_heaps(replay, task) || test_compute_residency(replay, task)) return 1;
    const uint64_t handles[] = {address, texture_id, sampler_id};
    return test_gpu_resource_replies(metal, task, handles, ram + 6 * page_size);
}

int main(void) {
    alarm(30);
    for (int cycle = 0; cycle < 6; cycle++) @autoreleasepool {
        HvCfgParams cfg = {.nr_cpus = 2};
        if (hv_machine_init(&machine, 4 << 20) ||
            hv_vmapple_create(&board, &machine, cpus, 64 << 20, NULL, NULL, &cfg, NULL)) return 1;
        hv_vmapple_reset_cpu(&board);
        HvPvgMetal *metal = hv_pvg_metal_create(board.pvg);
        if (!metal) { fprintf(stderr, "Metal replay unavailable; lifecycle test cannot run\n"); return 1; }
        CAMetalLayer *layer = [CAMetalLayer layer];
        hv_pvg_metal_set_layer(metal, (__bridge void *)layer);
        int failed = cycle == 0 ? test_resource_replies(metal) : 0;
        for (int i = 0; i < 64; i++) {
            uint32_t *cmd = calloc(6, sizeof *cmd);
            cmd[0] = 0x43; cmd[1] = 24; cmd[2] = i + 1;
            hv_pvg_metal_submit(metal, board.pvg, 0, cmd, 24);
        }
        hv_pvg_metal_cursor_moved(metal);
        hv_pvg_metal_set_layer(metal, NULL);
        hv_pvg_metal_destroy(metal);
        hv_vmapple_destroy(&board);
        hv_machine_free(&machine);
        if (failed) return 1;
    }
    puts("Metal lifecycle: 6 cycles, 384 GPU completions drained");
    return 0;
}
