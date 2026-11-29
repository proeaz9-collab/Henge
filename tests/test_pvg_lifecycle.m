#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>
#include "pvg_lite.h"
#include "vmapple.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* Exercise real Metal command completion while the guest board is destroyed.
   Empty execs avoid simulator limitations on guest buffer-backed textures. */
static HvMachine machine;
static HvCpu cpus[2];
static HvVmapple board;

static int test_buffer_address_reply(HvPvgMetal *metal) {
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

    /* Use the legacy object-list offset and exec format. The GPU address reply
       fits exactly in the last eight bytes of a mapped guest buffer. */
    const uint32_t objects[] = {0, 0, 0,
                                1 | (16 << 8), 2 * page_size + 0x100, 0,
                                1 | (16 << 8), 2 * page_size + 0x110, 0};
    memcpy(ram + 4 * page_size, objects, sizeof objects);
    const uint32_t buffers[] = {page_size, 0, 3, 0, page_size, 0, 4, 0};
    memcpy(ram + 5 * page_size + 0x100, buffers, sizeof buffers);
    const uint32_t info[] = {24, 4, 461, 24, 1, 2, page_size - 8, 0};
    memcpy(ram + 5 * page_size, info, sizeof info);

    const uint32_t exec[] = {0x37, 40, stamp, task, 0, 1, 2 * page_size, 0, sizeof info, 0};
    uint32_t *command = malloc(sizeof exec);
    if (!command) return 1;
    memcpy(command, exec, sizeof exec);
    hv_pvg_metal_submit(metal, board.pvg, channel, command, sizeof exec);
    hv_pvg_metal_quiesce(metal);

    uint64_t address;
    uint32_t completed;
    memcpy(&address, ram + 8 * page_size - sizeof address, sizeof address);
    memcpy(&completed, ram + channel * 4, sizeof completed);
    if (!address || completed != stamp) {
        fprintf(stderr, "Metal resource reply failed: address present %s, completion %u\n", address ? "yes" : "no", completed);
        return 1;
    }
    puts("Metal replay returned a GPU address in the last eight bytes of a guest buffer");
    return 0;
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
        int failed = cycle == 0 ? test_buffer_address_reply(metal) : 0;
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
