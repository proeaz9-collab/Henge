#include "../devices/pvg_tile_hash.h"
#include <assert.h>

int main(void) {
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
