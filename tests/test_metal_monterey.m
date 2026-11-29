#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

/* The selectors below are specific to the AppleParavirt driver in 21G115.
   Reuse its compute encoder to submit one information record, with its
   ordinary resource tracking, queue submission, and completion handling. */
@interface NSObject (MontereyParavirt)
- (id)serializer;
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)command
                            descriptor:(MTLComputePassDescriptor *)descriptor
                            serializer:(id)serializer;
- (BOOL)addResourceReference:(id<MTLResource>)resource isWrite:(BOOL)isWrite;
- (void *)getCommandBytesRetry:(NSUInteger)size forCommand:(uint32_t)tag;
- (uint32_t)serializerResourceRef;
@end

static void write_info_header(id encoder, SEL selector, uint8_t type, BOOL continuation) {
    Class compute = class_getSuperclass(object_getClass(encoder));
    IMP implementation = class_getMethodImplementation(compute, selector);
    ((void (*)(id, SEL, uint8_t, BOOL))implementation)(encoder, selector, type == 1 ? 4 : type, continuation);
}

static Class make_info_encoder(void) {
    Class compute = NSClassFromString(@"MTLSerializerComputeCommandEncoder");
    SEL header = sel_registerName("writeSegmentHeader:continuation:");
    Method method = class_getInstanceMethod(compute, header);
    if (!method || strcmp(method_getTypeEncoding(method), "v24@0:8C16B20") ||
        ![compute instancesRespondToSelector:@selector(initWithCommandBuffer:descriptor:serializer:)] ||
        ![compute instancesRespondToSelector:@selector(getCommandBytesRetry:forCommand:)]) return Nil;
    Class info = objc_allocateClassPair(compute, "HengeMontereyInfoProbe", 0);
    if (!info) return Nil;
    if (!class_addMethod(info, header, (IMP)write_info_header, method_getTypeEncoding(method))) {
        objc_disposeClassPair(info);
        return Nil;
    }
    objc_registerClassPair(info);
    return info;
}

static BOOL completed(id<MTLCommandBuffer> command, const char *operation) {
    [command commit];
    [command waitUntilCompleted];
    if (command.status == MTLCommandBufferStatusCompleted) return YES;
    fprintf(stderr, "%s: %s\n", operation, command.error.localizedDescription.UTF8String ?: "failed");
    return NO;
}

static BOOL request_address(id<MTLDevice> device, id<MTLCommandQueue> queue,
                            id<MTLBuffer> source, id<MTLBuffer> destination) {
    id serializer = [(NSObject *)device serializer];
    Class info = make_info_encoder();
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!serializer || !info || !command ||
        ![command respondsToSelector:@selector(addResourceReference:isWrite:)] ||
        ![source respondsToSelector:@selector(serializerResourceRef)] ||
        ![destination respondsToSelector:@selector(serializerResourceRef)]) return NO;

    const uint32_t payload[] = {[(NSObject *)source serializerResourceRef],
                                [(NSObject *)destination serializerResourceRef], 0, 0};
    if (!payload[0] || !payload[1]) return NO;
    NSObject *encoder = [[info alloc] initWithCommandBuffer:command
                                                 descriptor:[MTLComputePassDescriptor new]
                                                 serializer:serializer];
    if (!encoder) return NO;
    BOOL resources = [(NSObject *)command addResourceReference:source isWrite:NO] &&
                     [(NSObject *)command addResourceReference:destination isWrite:YES];
    void *record = resources ? [encoder getCommandBytesRetry:sizeof payload forCommand:461] : NULL;
    if (record) memcpy(record, payload, sizeof payload);
    [(id<MTLCommandEncoder>)encoder endEncoding];
    return record && completed(command, "Monterey information command");
}

static int run(id<MTLDevice> device, BOOL legacy_queue) {
    const NSUInteger bytes = 16 * 1024;
    const uint32_t expected = 0x23ab4651;
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLBuffer> source = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> arguments = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    if (!queue || !source.contents || !arguments.contents) return 1;
    memset(source.contents, 0, source.length);
    memset(arguments.contents, 0, arguments.length);
    uint64_t address;
    if (legacy_queue) {
        if (!request_address(device, queue, source, arguments)) {
            fputs("Monterey could not submit the GPU address request\n", stderr);
            return 1;
        }
        memcpy(&address, arguments.contents, sizeof address);
        if (!address) {
            fputs("The virtual GPU did not return a buffer address\n", stderr);
            return 1;
        }
        puts("Monterey's Metal command queue returned a GPU buffer address");
    } else if (@available(macOS 13.0, *)) {
        address = source.gpuAddress;
        if (!address) return 1;
        memcpy(arguments.contents, &address, sizeof address);
    } else {
        return 77;
    }

    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion2_3;
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:@"#include <metal_stdlib>\n"
        "using namespace metal;\n"
        "struct Arguments { device uint *output [[id(0)]]; };\n"
        "kernel void probe(constant Arguments &args [[buffer(0)]]) { *args.output = 0x23ab4651; }"
                                                    options:options error:&error];
    id<MTLFunction> function = [library newFunctionWithName:@"probe"];
    id<MTLComputePipelineState> state = function ? [device newComputePipelineStateWithFunction:function error:&error] : nil;
    if (!state) {
        fprintf(stderr, "Monterey address shader: %s\n", error.localizedDescription.UTF8String ?: "missing pipeline");
        return 1;
    }
    id<MTLCommandBuffer> command = [queue commandBuffer];
    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:state];
    [encoder setBuffer:arguments offset:0 atIndex:0];
    [encoder useResource:source usage:MTLResourceUsageWrite];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [encoder endEncoding];
    if (!completed(command, "Monterey indirect buffer shader")) return 1;
    uint32_t result;
    memcpy(&result, source.contents, sizeof result);
    if (result != expected) {
        fprintf(stderr, "Monterey indirect write expected %08x, received %08x\n", expected, result);
        return 1;
    }
    puts(legacy_queue ? "Monterey's shader wrote to guest memory through the queried address"
                      : "The Metal 2.3 probe shader wrote through the public GPU address");
    return 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        alarm(30);
        if (argc == 2 && !strcmp(argv[1], "--check-shader")) {
            id<MTLDevice> device = MTLCreateSystemDefaultDevice();
            return device ? run(device, NO) : 77;
        }
        if (argc != 1) return 2;
        char build[32] = {0};
        size_t length = sizeof build;
        if (sysctlbyname("kern.osversion", build, &length, NULL, 0) || strcmp(build, "21G115")) {
            fputs("This probe requires macOS Monterey build 21G115\n", stderr);
            return 77;
        }
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        Class paravirt = NSClassFromString(@"AppleParavirtDevice");
        if (!device || !paravirt || ![device isKindOfClass:paravirt] ||
            ![device respondsToSelector:@selector(serializer)]) {
            fputs("This probe requires Monterey's paravirtual Metal device\n", stderr);
            return 77;
        }
        return run(device, YES);
    }
}
