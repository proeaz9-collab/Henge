#include "../devices/pvg_tile_hash.h"
#include <assert.h>

static void check_samples(void) {
    uint8_t data[2058] = {0};
    const unsigned strides[] = {0, 8, 64, 71, 117, 4096};
    for (unsigned k = 0; k < sizeof strides / sizeof strides[0]; ++k) {
        unsigned step = strides[k], stride = step < 8 ? 8 : step;
        for (unsigned n = 0; n < sizeof data - 1; n += 13) {
            uint64_t blank = hv_pvg_sample_hash(data + 1, n, step);
            for (unsigned pos = 0; pos + 8 <= n; pos += stride) {
                for (unsigned byte = 1; byte <= 8; byte++) {
                    data[pos + byte] = 0x40;
                    assert(hv_pvg_sample_hash(data + 1, n, step) != blank);
                    data[pos + byte] = 0;
                }
            }
        }
    }
    assert(hv_pvg_sample_hash(data, 8, UINT64_MAX) == hv_pvg_sample_hash(data, 8, 8));
}

int main(void) {
    check_samples();
    uint8_t tile[260] = {0};
    for (unsigned length = 1; length <= 257; ++length) {
        const uint64_t blank = hv_pvg_tile_hash(tile + 1, length);
        for (unsigned i = 1; i <= length; ++i) {
            tile[i] = 0x53;
            assert(hv_pvg_tile_hash(tile + 1, length) != blank);
            tile[i] = 0;
        }
    }
    static uint8_t page[HV_FULL_TILE_LIMIT];
    const uint64_t before = hv_pvg_tile_hash(page, sizeof page);
    page[sizeof page - 1] = 1;
    assert(hv_pvg_tile_hash(page, sizeof page) != before);
    return 0;
}
