#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The second dispatch samples through a texture and sampler and writes through
   a buffer. All three references come from the first dispatch's GPU writes. */
static NSString *const source =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "struct Args {\n"
     "    device uint *result [[id(0)]];\n"
     "    texture2d<float> image [[id(1)]];\n"
     "    sampler filter [[id(2)]];\n"
     "};\n"
     "kernel void bind_result(device const Args &input [[buffer(0)]],\n"
     "                        device Args &output [[buffer(1)]]) {\n"
     "    output.result = input.result;\n"
     "    output.image = input.image;\n"
     "    output.filter = input.filter;\n"
     "}\n"
     "kernel void write_result(device const Args &args [[buffer(0)]],\n"
     "                         uint index [[thread_position_in_grid]]) {\n"
     "    float sample = args.image.sample(args.filter, float2(0.5), level(0)).r;\n"
     "    args.result[index] = 0x31415900u + uint(rint(sample * 256.0f)) + index;\n"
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

static void describe_encoding(const char *name, NSData *data, uint64_t value) {
    const uint8_t *bytes = data.bytes;
    for (NSUInteger offset = 0; value && offset + sizeof value <= data.length; offset += sizeof value) {
        uint64_t word;
        memcpy(&word, bytes + offset, sizeof word);
        if (word == value) {
            printf("Metal 2.3 %s matches the public GPU handle at byte %lu\n", name, (unsigned long)offset);
            return;
        }
    }
    printf("Metal 2.3 %s does not contain the public GPU handle as an aligned word\n", name);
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
    MTLTextureDescriptor *image_desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm
                                                                                        width:2 height:1 mipmapped:NO];
    image_desc.storageMode = MTLStorageModeShared;
    image_desc.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> image = [device newTextureWithDescriptor:image_desc];
    MTLSamplerDescriptor *filter_desc = [MTLSamplerDescriptor new];
    filter_desc.supportArgumentBuffers = YES;
    filter_desc.minFilter = MTLSamplerMinMagFilterLinear;
    filter_desc.magFilter = MTLSamplerMinMagFilterLinear;
    id<MTLSamplerState> filter = [device newSamplerStateWithDescriptor:filter_desc];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!result || !input || !output || !image || !filter || !command) {
        fputs("Metal resource allocation failed\n", stderr);
        return 1;
    }
    const uint8_t pixels[] = {0, 255};
    [image replaceRegion:MTLRegionMake2D(0, 0, 2, 1) mipmapLevel:0 withBytes:pixels bytesPerRow:sizeof pixels];
    memset(result.contents, 0, result.length);
    memset(input.contents, 0, input.length);
    memset(output.contents, 0, output.length);
    [input_encoder setArgumentBuffer:input offset:0];
    [input_encoder setBuffer:result offset:0 atIndex:0];
    [input_encoder setTexture:image atIndex:1];
    [input_encoder setSamplerState:filter atIndex:2];
    if (@available(macOS 13.0, *)) {
        NSData *data = [NSData dataWithBytesNoCopy:input.contents length:input_encoder.encodedLength freeWhenDone:NO];
        describe_encoding("buffer address", data, result.gpuAddress);
        describe_encoding("texture ID", data, image.gpuResourceID._impl);
        describe_encoding("sampler ID", data, filter.gpuResourceID._impl);
    }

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
    [command commit];
    [command waitUntilCompleted];

    if (command.status != MTLCommandBufferStatusCompleted) {
        const char *reason = command.error.localizedDescription.UTF8String;
        fprintf(stderr, "Tier 2 dispatch failed: %s\n", reason ? reason : "unknown Metal error");
        return 1;
    }
    const uint32_t *data = result.contents;
    for (NSUInteger index = 0; index < words; index++) {
        uint32_t expected = 0x31415900u + 128u + (uint32_t)index;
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
