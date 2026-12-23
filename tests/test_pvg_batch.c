#include "../devices/pvg_batch.h"
#include <assert.h>
#include <string.h>

static void check(uint32_t op, uint32_t width) {
    uint32_t words[3 + 257 * 6 + 4 * 3];
    HvPvgBatch batch;
    for (uint32_t count = 0; count <= 257; ++count) {
        memset(words, 0xa5, sizeof words);
        words[0] = 1;
        words[1] = count;
        words[2] = 3;
        for (unsigned i = 0; i < count; ++i) {
            words[3 + i * width] = 1000 + i;
            words[4 + i * width] = i & 7;
        }
        uint64_t buffers[] = {432, 80, 648, 128, 970, 799};
        memcpy(words + 3 + count * width, buffers, sizeof buffers);
        uint32_t bytes = 12 + count * width * 4 + sizeof buffers;
        assert(!hv_pvg_batch(&batch, words, bytes - 1, op));
        assert(hv_pvg_batch(&batch, words, bytes, op));
        for (unsigned i = 0; i < count; ++i) {
            assert(batch.resources[i * batch.stride] == 1000 + i);
            assert(batch.resources[i * batch.stride + 1] == (i & 7));
        }
        assert(!memcmp(batch.buffers, buffers, sizeof buffers));
    }
}

int main(void) {
    check(0x37, 6);
    check(0x43, 2);
    check(0x45, 2);
    HvPvgBatch batch;
    uint32_t args[] = {1, 0, 0};
    assert(hv_pvg_batch(&batch, args, 12, 0x37));
    assert(!hv_pvg_batch(&batch, args, 11, 0x37));
    assert(!hv_pvg_batch(&batch, args, 12, 0x39));
    args[1] = 65536;
    assert(!hv_pvg_batch(&batch, args, UINT32_MAX, 0x37));
    args[1] = UINT32_MAX;
    assert(!hv_pvg_batch(&batch, args, UINT32_MAX, 0x43));
    args[1] = 0;
    args[2] = UINT32_MAX;
    assert(!hv_pvg_batch(&batch, args, UINT32_MAX, 0x45));
    assert(hv_pvg_scratch_size(8) == 16384);
    assert(hv_pvg_scratch_size(16385) == 32768);
    assert(hv_pvg_scratch_size(1048576) == 1048576);
    assert(!hv_pvg_scratch_size(1048577));
    assert(!hv_pvg_scratch_size(UINT32_MAX));
}
