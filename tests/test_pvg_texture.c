/* The entry macOS 13.6's driver wrote for Blender's 1057x636 depth and stencil texture: its first 96 bytes as
   henge.log has them. The log stops there, so the stencil's mip and the record after it are filled in here. */
#undef NDEBUG
#include <assert.h>
#include <stdio.h>
#include "../devices/pvg_texture.h"

int main(void) {
    uint32_t w[44] = {0x00524000, 0, 0x2e45, 0x00010001, 0, 0, 0x002907f0, 0, 0x04010101, 0, 0, 0x002907f0,
                      0, 0x1084, 0, 0x421, 0x27c, 1, 0x00010001, 0x002907f0, 0, 0x002907f0, 0, 0x01010101,
                      0, 0, 0x002907f0, 0, 0x1084, 0, 0x421, 0x27c, 1, 1, 44, 7};
    const uint8_t *d = (const uint8_t *)w;
    PvgTexturePlane p[2];
    assert(pvg_texture_planes(d, 176, 2, p) == 33 * 4);
    assert(p[0].mips == 1 && p[0].slices == 1 && p[0].base == 0 && p[0].stride == 0x2907f0 && p[0].block_h == 1);
    assert(p[0].table == 36 && p[1].table == 96);
    assert(p[1].mips == 1 && p[1].slices == 1 && p[1].base == 0x2907f0 && p[1].stride == 0x2907f0);
    /* depth: 4 bytes a pixel, all its rows in one plane, both planes in the texture's memory */
    uint64_t row, length;
    uint32_t width, height;
    memcpy(&row, d + p[0].table + 0x10, 8), memcpy(&width, d + p[0].table + 0x18, 4), memcpy(&height, d + p[0].table + 0x1c, 4);
    memcpy(&length, d, 8);
    assert(width == 1057 && height == 636 && row == width * 4 && row * height == p[0].stride);
    assert(p[1].base + p[1].stride <= length);
    /* one plane, as before: the record follows its mips */
    assert(pvg_texture_planes(d, 176, 1, p) == 72);
    /* short entries, a mip count that runs past the end, planes that disagree */
    for (uint32_t n = 0; n < 144; n++) assert(!pvg_texture_planes(d, n, 2, p));
    assert(pvg_texture_planes(d, 144, 2, p));
    w[18] = 0x00010002;
    assert(!pvg_texture_planes(d, 176, 2, p));
    w[3] = 0x00013fff;
    assert(!pvg_texture_planes(d, 176, 1, p));
    puts("pvg texture entries: ok");
    return 0;
}
