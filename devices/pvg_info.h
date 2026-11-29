#ifndef HENGEVM_PVG_INFO_H
#define HENGEVM_PVG_INFO_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct HvPvgInfoQuery {
    uint32_t resource, destination;
    uint64_t offset;
    size_t reply_size;
} HvPvgInfoQuery;

/* Each request has its own destination position and reply size. The guest
   can put a reply at the end of a buffer with only those bytes available. */
static inline int hv_pvg_info_decode(uint32_t tag, const uint8_t *data, size_t size, HvPvgInfoQuery *query) {
    size_t destination_at = 4, reply_size;
    switch (tag) {
    case 450: /* compute pipeline limits and indirect command support */
        reply_size = 25;
        break;
    case 457: /* render pipeline limits and flags */
        reply_size = 10;
        break;
    case 460: /* object identifier, with a kind before the destination */
        destination_at = 8;
        reply_size = 8;
        break;
    case 461: case 463: /* buffer or heap GPU address */
        reply_size = 8;
        break;
    case 462: case 464: case 466: case 467: case 468: /* GPU resource ID and index */
        reply_size = 16;
        break;
    case 451: case 469: /* texture heap size and alignment */
        destination_at = tag == 451 ? 0x20 : 0x28;
        reply_size = 16;
        break;
    default:
        return 0;
    }
    if (size < destination_at + 12) return 0;
    memcpy(&query->resource, data, sizeof query->resource);
    memcpy(&query->destination, data + destination_at, sizeof query->destination);
    memcpy(&query->offset, data + destination_at + 4, sizeof query->offset);
    query->reply_size = reply_size;
    return 1;
}

static inline uint8_t *hv_pvg_info_reply(uint8_t *buffer, uint64_t length, const HvPvgInfoQuery *query) {
    if (!buffer || query->offset > length || query->reply_size > length - query->offset) return NULL;
    return buffer + query->offset;
}

#endif
