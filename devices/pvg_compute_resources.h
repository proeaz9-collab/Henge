#pragma once
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

static inline BOOL hv_extended_resources(const char *value) {
    return value && value[0] == '1' && value[1] == 0;
}

/* Owned by a single exec, never shared between guest tasks or frames. */
@interface HvComputeResources : NSObject {
@public
    NSMutableArray<id<MTLHeap>> *heaps;
    NSMutableArray<id<MTLResource>> *reads, *writes;
}
- (void)bind:(id<MTLComputeCommandEncoder>)encoder;
@end

@implementation HvComputeResources
- (instancetype)init {
    if ((self = [super init])) {
        heaps = [NSMutableArray new];
        reads = [NSMutableArray new];
        writes = [NSMutableArray new];
    }
    return self;
}
- (void)bind:(id<MTLComputeCommandEncoder>)encoder {
    /* Apply heaps before writable views. Metal requires a declaration on
       each encoder, even when its predecessor used the same resources. */
    for (id<MTLHeap> heap in heaps) [encoder useHeap:heap];
    for (unsigned pass = 0; pass < 2; pass++) {
        NSArray<id<MTLResource>> *items = pass ? writes : reads;
        MTLResourceUsage usage = MTLResourceUsageRead;
        if (pass) usage |= MTLResourceUsageWrite;
        NSUInteger count = items.count;
        for (NSUInteger i = 0; i < count; i += 64) {
            id<MTLResource> __unsafe_unretained batch[64];
            NSUInteger n = MIN(count - i, 64u);
            [items getObjects:batch range:NSMakeRange(i, n)];
            [encoder useResources:batch count:n usage:usage];
        }
    }
}
@end

/* One hand-back per distinct texture, in first-use order. */
static inline BOOL hv_pvg_track_attachment(NSMutableOrderedSet *list, id texture) {
    NSUInteger before = list.count;
    [list addObject:texture];
    return list.count != before;
}
