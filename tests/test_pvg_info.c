#include <assert.h>
#include "../devices/pvg_info.h"

int main(void) {
    const uint32_t cases[][2] = {{450,25},{451,16},{457,10},{460,8},{461,8},{462,16},
                                 {463,8},{464,16},{466,16},{467,16},{468,16},{469,16}};
    for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; ++i) {
        uint32_t tag = cases[i][0], size = cases[i][1];
        assert(pvg_reply_fits(tag, 128 - size, 128));
        assert(!pvg_reply_fits(tag, 129 - size, 128));
        assert(!pvg_reply_fits(tag, UINT64_MAX - 1, 128));
        assert(!pvg_reply_fits(tag, 0, 0));
    }
    assert(!pvg_reply_fits(999, 0, 128));
}
