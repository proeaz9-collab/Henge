#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The second dispatch can reach the result only through an argument buffer
   written by the first dispatch. A direct buffer binding would exercise Tier 1. */
static NSString *const source =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "struct Args { device uint *result [[id(0)]]; };\n"
     "kernel void bind_result(device const Args &input [[buffer(0)]],\n"
     "                        device Args &output [[buffer(1)]]) {\n"
     "    output.result = input.result;\n"
     "}\n"
     "kernel void write_result(device const Args &args [[buffer(0)]],\n"
     "                         uint index [[thread_position_in_grid]]) {\n"
     "    args.result[index] = 0x31415900u + index;\n"
     "}\n";

static void describe_device(id<MTLDevice> device) {
    printf("Metal device: %s, Tier %u, Mac2 %s, barycentrics %s\n",
           device.name.UTF8String, device.argumentBuffersSupport == MTLArgumentBuffersTier2 ? 2u : 1u,
           [device supportsFamily:MTLGPUFamilyMac2] ? "yes" : "no",
           device.supportsShaderBarycentricCoordinates ? "yes" : "no");

    const char *selectors[] = {"argumentBuffersSupport", "indirectArgumentBufferCapabilities",
                               "newIndirectArgumentBufferLayoutWithStructType:", "indirectArgumentBufferDecodingData",
                               "setIndirectArgumentBufferDecodingData:", "featureProfile"};
    for (Class cls = object_getClass(device); cls; cls = class_getSuperclass(cls)) {
        unsigned int count = 0;
        Method *methods = class_copyMethodList(cls, &count);
        for (unsigned int i = 0; i < count; i++) {
            const char *method = sel_getName(method_getName(methods[i]));
            for (size_t j = 0; j < sizeof selectors / sizeof selectors[0]; j++) {
                if (!strcmp(method, selectors[j]))
                    printf("%s %s\n", class_getName(cls), method);
            }
        }
        free(methods);
    }
}

static int run(id<MTLDevice> device) {
    describe_device(device);
    if (device.argumentBuffersSupport != MTLArgumentBuffersTier2) {
        fprintf(stderr, "%s reports no Metal Argument Buffers Tier 2\n", device.name.UTF8String);
        return 77;
    }

    MTLCompileOptions *options = [MTLCompileOptions new];
    options.languageVersion = MTLLanguageVersion2_3;
    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:source options:options error:&error];
    if (!library) { fprintf(stderr, "Metal library: %s\n", error.localizedDescription.UTF8String); return 1; }
    id<MTLFunction> bind = [library newFunctionWithName:@"bind_result"];
    id<MTLFunction> write = [library newFunctionWithName:@"write_result"];
    if (!bind || !write) { fputs("Missing compute functions\n", stderr); return 1; }

    id<MTLComputePipelineState> bind_state = [device newComputePipelineStateWithFunction:bind error:&error];
    if (!bind_state) { fprintf(stderr, "Bind pipeline: %s\n", error.localizedDescription.UTF8String); return 1; }
    id<MTLComputePipelineState> write_state = [device newComputePipelineStateWithFunction:write error:&error];
    if (!write_state) { fprintf(stderr, "Write pipeline: %s\n", error.localizedDescription.UTF8String); return 1; }

    id<MTLArgumentEncoder> input_encoder = [bind newArgumentEncoderWithBufferIndex:0];
    id<MTLArgumentEncoder> output_encoder = [bind newArgumentEncoderWithBufferIndex:1];
    id<MTLArgumentEncoder> write_encoder = [write newArgumentEncoderWithBufferIndex:0];
    if (!input_encoder.encodedLength || !output_encoder.encodedLength || !write_encoder.encodedLength) {
        fputs("Metal could not construct the argument layouts\n", stderr);
        return 1;
    }

    const NSUInteger words = 4;
    id<MTLBuffer> result = [device newBufferWithLength:words * sizeof(uint32_t) options:MTLResourceStorageModeShared];
    id<MTLBuffer> input = [device newBufferWithLength:input_encoder.encodedLength options:MTLResourceStorageModeShared];
    id<MTLBuffer> output = [device newBufferWithLength:MAX(output_encoder.encodedLength, write_encoder.encodedLength)
                                              options:MTLResourceStorageModeShared];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!result || !input || !output || !command) { fputs("Metal resource allocation failed\n", stderr); return 1; }
    memset(result.contents, 0, result.length);
    memset(output.contents, 0, output.length);
    [input_encoder setArgumentBuffer:input offset:0];
    [input_encoder setBuffer:result offset:0 atIndex:0];

    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:bind_state];
    [encoder setBuffer:input offset:0 atIndex:0];
    [encoder setBuffer:output offset:0 atIndex:1];
    [encoder useResource:result usage:MTLResourceUsageWrite];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
    [encoder endEncoding];

    encoder = [command computeCommandEncoder];
    if (!encoder) return 1;
    [encoder setComputePipelineState:write_state];
    [encoder setBuffer:output offset:0 atIndex:0];
    [encoder useResource:result usage:MTLResourceUsageWrite];
    [encoder dispatchThreadgroups:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(words, 1, 1)];
    [encoder endEncoding];
    [command commit];
    [command waitUntilCompleted];

    if (command.status != MTLCommandBufferStatusCompleted) {
        const char *reason = command.error.localizedDescription.UTF8String;
        fprintf(stderr, "Tier 2 dispatch failed: %s\n", reason ? reason : "unknown Metal error");
        return 1;
    }
    const uint32_t *data = result.contents;
    for (NSUInteger index = 0; index < words; index++) {
        uint32_t expected = 0x31415900u + (uint32_t)index;
        if (data[index] != expected) {
            fprintf(stderr, "GPU result word %lu: expected %08x, received %08x\n", (unsigned long)index, expected, data[index]);
            return 1;
        }
    }
    printf("%s wrote and used a Tier 2 argument buffer on the GPU\n", device.name.UTF8String);
    return 0;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fputs("No Metal device\n", stderr); return 77; }
        return run(device);
    }
}
