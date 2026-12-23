#pragma once
#include <stdbool.h>
#include <stdint.h>

/* References and flags occupy the first two words in both wire formats.
   macOS 13's 0x37 adds four words per entry. The command owns the storage. */
typedef struct {
    const uint32_t *resources;
    const uint8_t *buffers;
    uint32_t stride;
} HvPvgBatch;

static inline bool hv_pvg_batch(HvPvgBatch *batch, const uint32_t *args, uint32_t len, uint32_t op) {
    if (len < 12 || (op != 0x37 && op != 0x43 && op != 0x45)) return false;
    uint32_t nr = args[1], nb = args[2], stride = op == 0x37 ? 6 : 2;
    if (op == 0x37 && (nr >= 65536 || nb >= 65536)) return false;
    if (12 + nr * 4ull * stride + nb * 16ull > len) return false;
    batch->resources = args + 3;
    batch->buffers = (const uint8_t *)(batch->resources + nr * stride);
    batch->stride = stride;
    return true;
}

/* Keep a bounded working set per serial Metal worker. Large one-offs are
   handled separately and cannot pin a 64 MiB allocation between frames. */
static inline uint32_t hv_pvg_scratch_size(uint32_t bytes) {
    if (bytes > (1u << 20)) return 0;
    uint32_t size = 16384;
    while (size < bytes) size <<= 1;
    return size;
}
