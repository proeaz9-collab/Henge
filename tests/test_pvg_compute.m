#import "../devices/pvg_compute_resources.h"
#include <assert.h>

/* Exercise binding without requiring a real GPU on the CI runner. */
@interface TestEncoder : NSObject {
@public
    NSUInteger heaps, reads, writes, calls;
}
@end
@implementation TestEncoder
- (void)useHeap:(id<MTLHeap>)heap {
    assert(heap && calls == 0);
    heaps++;
}
- (void)useResources:(const id<MTLResource> [])items count:(NSUInteger)n usage:(MTLResourceUsage)usage {
    assert(heaps == 1 && n > 0 && n <= 64);
    assert(usage & MTLResourceUsageRead);
    BOOL write = (usage & MTLResourceUsageWrite) != 0;
    NSUInteger *counter = write ? &writes : &reads;
    for (NSUInteger i = 0; i < n; i++) {
        assert([(NSNumber *)items[i] unsignedIntegerValue] == *counter);
        ++*counter;
    }
    calls++;
}
@end

int main(void) {
    @autoreleasepool {
        assert(!hv_extended_resources(NULL));
        assert(!hv_extended_resources("0"));
        assert(!hv_extended_resources("10"));
        assert(hv_extended_resources("1"));
        HvComputeResources *list = [HvComputeResources new];
        [list->heaps addObject:(id)@1];
        for (unsigned i = 0; i < 257; i++) [list->reads addObject:(id)@(i)];
        for (unsigned i = 0; i < 64; i++) [list->writes addObject:(id)@(i)];
        for (int pass = 0; pass < 2; pass++) {
            TestEncoder *e = [TestEncoder new];
            [list bind:(id)e];
            assert(e->heaps == 1 && e->reads == 257 && e->writes == 64 && e->calls == 6);
        }
    }
}
