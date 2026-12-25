#pragma once
#include <stdint.h>
#include <string.h>

/* A guest texture's entry: {length 8, page 4}, a layout for each plane, {tag, size, ref}, the description.
   One plane, or two when depth and stencil share a texture (object type 12). A layout is 0x18 bytes,
   {mips 16, slices 16, base 8, stride 8, 0, block height, 0, bytes a pixel}, then 36 bytes for each mip:
   {offset 8, size 8, row 8, width 4, height 4, depth 4}. */
typedef struct {
    uint32_t mips, slices;
    uint64_t base, stride;
    uint8_t block_h;
    uint32_t table; /* where its mips are in the entry */
} PvgTexturePlane;

/* Where the {tag, size, ref} record is, or 0 for an entry too short to hold it all, or whose planes disagree. */
static inline uint32_t pvg_texture_planes(const uint8_t *d, uint32_t size, uint32_t planes, PvgTexturePlane *out) {
    uint32_t at = 12;
    for (uint32_t i = 0; i < planes; i++) {
        if (at + 0x18 > size) return 0;
        uint16_t mips, slices;
        memcpy(&mips, d + at, 2), memcpy(&slices, d + at + 2, 2);
        out[i].mips = mips & 0x3fff, out[i].slices = slices;
        memcpy(&out[i].base, d + at + 4, 8), memcpy(&out[i].stride, d + at + 12, 8);
        out[i].block_h = d[at + 0x15];
        out[i].table = at + 0x18;
        at += 0x18 + out[i].mips * 36;
        if (at > size || (i && (out[i].mips != out[0].mips || out[i].slices != out[0].slices))) return 0;
    }
    return size - at < 12 ? 0 : at;
}
