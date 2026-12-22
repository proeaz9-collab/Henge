#pragma once
#include <stdint.h>
#include <stdbool.h>

/* Bytes written by the PVG info replies, excluding any trailing padding. */
static inline uint32_t pvg_reply_size(uint32_t tag) {
    switch (tag) {
    case 450: return 25;
    case 457: return 10;
    case 460: case 461: case 463: return 8;
    case 451: case 462: case 464: case 466: case 467: case 468: case 469: return 16;
    default: return 0;
    }
}

static inline bool pvg_reply_fits(uint32_t tag, uint64_t off, uint64_t length) {
    uint32_t size = pvg_reply_size(tag);
    return size && off <= length && size <= length - off;
}
