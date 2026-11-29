#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#include <unistd.h>

#include "metal_tier2_shader.h"

/* The selectors below are specific to the AppleParavirt driver in 21G115.
   Reuse its compute encoder to submit information records, with its
   ordinary resource tracking, queue submission, and completion handling. */
@interface NSObject (MontereyParavirt)
- (id)serializer;
- (instancetype)initWithCommandBuffer:(id<MTLCommandBuffer>)command
                            descriptor:(MTLComputePassDescriptor *)descriptor
                            serializer:(id)serializer;
- (BOOL)addResourceReference:(id<MTLResource>)resource isWrite:(BOOL)isWrite;
- (BOOL)addStateReference:(id)state;
- (void *)getCommandBytesRetry:(NSUInteger)size forCommand:(uint32_t)tag;
- (uint32_t)serializerResourceRef;
- (uint32_t)samplerRef;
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

static BOOL encode_query(NSObject *encoder, uint32_t tag, uint32_t resource, uint32_t destination, uint32_t offset) {
    const uint32_t payload[] = {resource, destination, offset, 0};
    void *record = [encoder getCommandBytesRetry:sizeof payload forCommand:tag];
    if (!record) return NO;
    memcpy(record, payload, sizeof payload);
    return YES;
}

enum { buffer_reply = 0, texture_reply = 2, sampler_reply = 4 };

static BOOL request_handles(id<MTLCommandQueue> queue, id<MTLBuffer> result, id<MTLTexture> image,
                            id<MTLSamplerState> sampler, id<MTLBuffer> replies) {
    id<MTLDevice> device = queue.device;
    id serializer = [(NSObject *)device serializer];
    Class info = make_info_encoder();
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!serializer || !info || !command ||
        ![command respondsToSelector:@selector(addResourceReference:isWrite:)] ||
        ![command respondsToSelector:@selector(addStateReference:)] ||
        ![result respondsToSelector:@selector(serializerResourceRef)] ||
        ![image respondsToSelector:@selector(serializerResourceRef)] ||
        ![replies respondsToSelector:@selector(serializerResourceRef)] ||
        ![sampler respondsToSelector:@selector(samplerRef)]) return NO;

    uint32_t result_ref = [(NSObject *)result serializerResourceRef];
    uint32_t image_ref = [(NSObject *)image serializerResourceRef];
    uint32_t sampler_ref = [(NSObject *)sampler samplerRef];
    uint32_t reply_ref = [(NSObject *)replies serializerResourceRef];
    if (!result_ref || !image_ref || !sampler_ref || !reply_ref) return NO;
    NSObject *encoder = [[info alloc] initWithCommandBuffer:command
                                                 descriptor:[MTLComputePassDescriptor new]
                                                 serializer:serializer];
    if (!encoder) return NO;
    NSObject *tracked = (NSObject *)command;
    BOOL encoded = [tracked addResourceReference:result isWrite:NO] &&
                   [tracked addResourceReference:image isWrite:NO] &&
                   [tracked addStateReference:sampler] &&
                   [tracked addResourceReference:replies isWrite:YES] &&
                   encode_query(encoder, 461, result_ref, reply_ref, buffer_reply * sizeof(uint64_t)) &&
                   encode_query(encoder, 462, image_ref, reply_ref, texture_reply * sizeof(uint64_t)) &&
                   encode_query(encoder, 464, sampler_ref, reply_ref, sampler_reply * sizeof(uint64_t));
    [(id<MTLCommandEncoder>)encoder endEncoding];
    return encoded && completed(command, "Monterey information commands");
}

static int run(id<MTLDevice> device, BOOL legacy_queue) {
    const NSUInteger bytes = 16 * 1024;
    const NSUInteger words = 4;
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLBuffer> result = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> input = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> output = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    MTLTextureDescriptor *image_desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm
                                                                                       width:2 height:1 mipmapped:NO];
    image_desc.usage = MTLTextureUsageShaderRead;
    image_desc.storageMode = MTLStorageModePrivate;
    id<MTLTexture> image = [device newTextureWithDescriptor:image_desc];
    MTLSamplerDescriptor *sampler_desc = [MTLSamplerDescriptor new];
    sampler_desc.supportArgumentBuffers = YES;
    sampler_desc.minFilter = MTLSamplerMinMagFilterLinear;
    sampler_desc.magFilter = MTLSamplerMinMagFilterLinear;
    __attribute__((objc_precise_lifetime)) id<MTLSamplerState> sampler = [device newSamplerStateWithDescriptor:sampler_desc];
    if (!queue || !result.contents || !input.contents || !output.contents || !image || !sampler) return 1;
    memset(result.contents, 0, result.length);
    memset(input.contents, 0, input.length);
    memset(output.contents, 0, output.length);
    uint64_t handles[3];
    if (legacy_queue) {
        id<MTLBuffer> replies = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
        if (!replies.contents) return 1;
        memset(replies.contents, 0, replies.length);
        if (!request_handles(queue, result, image, sampler, replies)) {
            fputs("Monterey could not submit the GPU resource requests\n", stderr);
            return 1;
        }
        const uint64_t *values = replies.contents;
        handles[0] = values[buffer_reply];
        handles[1] = values[texture_reply];
        handles[2] = values[sampler_reply];
    } else if (@available(macOS 13.0, *)) {
        handles[0] = result.gpuAddress;
        handles[1] = image.gpuResourceID._impl;
        handles[2] = sampler.gpuResourceID._impl;
    } else {
        return 77;
    }
    if (!handles[0] || !handles[1] || !handles[2]) {
        fprintf(stderr, "Missing GPU handle: buffer %s, texture %s, sampler %s\n",
                handles[0] ? "ok" : "missing", handles[1] ? "ok" : "missing", handles[2] ? "ok" : "missing");
        return 1;
    }
    puts(legacy_queue ? "Monterey's queue returned all three GPU handles" : "Public Metal returned all three GPU handles");
    memcpy(input.contents, handles, sizeof handles);

    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion2_3;
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:hv_metal_tier2_source options:options error:&error];
    id<MTLFunction> bind = [library newFunctionWithName:@"bind_result"];
    id<MTLFunction> write = [library newFunctionWithName:@"write_result"];
    id<MTLComputePipelineState> bind_state = bind ? [device newComputePipelineStateWithFunction:bind error:&error] : nil;
    id<MTLComputePipelineState> write_state = bind_state && write ? [device newComputePipelineStateWithFunction:write error:&error] : nil;
    if (!write_state) {
        fprintf(stderr, "Metal 2.3 Tier 2 pipelines: %s\n", error.localizedDescription.UTF8String ?: "missing function");
        return 1;
    }

    const uint8_t pixels[256] = {0, 255};
    id<MTLBuffer> upload = [device newBufferWithBytes:pixels length:sizeof pixels options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
    if (!upload || !blit) return 1;
    [blit copyFromBuffer:upload sourceOffset:0 sourceBytesPerRow:sizeof pixels sourceBytesPerImage:sizeof pixels
              sourceSize:MTLSizeMake(2, 1, 1) toTexture:image destinationSlice:0 destinationLevel:0
       destinationOrigin:MTLOriginMake(0, 0, 0)];
    [blit endEncoding];

    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:bind_state];
    [encoder setBuffer:input offset:0 atIndex:0];
    [encoder setBuffer:output offset:0 atIndex:1];
    [encoder useResource:result usage:MTLResourceUsageWrite];
    [encoder useResource:image usage:MTLResourceUsageRead];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [encoder endEncoding];

    encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:write_state];
    [encoder setBuffer:output offset:0 atIndex:0];
    [encoder useResource:result usage:MTLResourceUsageWrite];
    [encoder useResource:image usage:MTLResourceUsageRead];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(words, 1, 1)];
    [encoder endEncoding];
    if (!completed(command, "Metal 2.3 Tier 2 dispatch")) return 1;
    const uint32_t *values = result.contents;
    for (NSUInteger i = 0; i < words; i++) {
        uint32_t expected = HV_METAL_TIER2_EXPECTED_WORD + (uint32_t)i;
        if (values[i] != expected) {
            fprintf(stderr, "Indirect output %lu: expected %08x, received %08x\n",
                    (unsigned long)i, expected, values[i]);
            return 1;
        }
    }
    puts(legacy_queue ? "Monterey rewrote and used all three queried resources on the GPU"
                      : "Metal 2.3 rewrote and used the buffer, texture, and sampler from public GPU handles");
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
