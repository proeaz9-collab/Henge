#!/bin/bash
# Run inside the guest. Uses the macOS Command Line Tools, no Blender or sudo.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/test.m" <<'OBJC'
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#define CHECK(x, msg) do { if (!(x)) { NSLog(@"Failed: %@", (msg)); return 1; } } while (0)
// A single level encoded by the CPU works on both tiers. Use a separate
// library so a Tier 1 device never has to compile the nested pointer shader.
static int baseline(id<MTLDevice> d) {
    NSString *src =
        @"#include <metal_stdlib>\nusing namespace metal;\n"
         "struct Args { device const uint *data [[id(0)]]; };\n"
         "kernel void flat(constant Args &args [[buffer(0)]], device uint *out [[buffer(1)]])"
         " { out[0] = args.data[0] + 7u; }\n";
    NSError *error = nil;
    id<MTLLibrary> lib = [d newLibraryWithSource:src options:nil error:&error];
    CHECK(lib, error);
    id<MTLFunction> fn = [lib newFunctionWithName:@"flat"];
    CHECK(fn, @"flat kernel");
    id<MTLComputePipelineState> pipeline = [d newComputePipelineStateWithFunction:fn error:&error];
    CHECK(pipeline, error);
    id<MTLArgumentEncoder> args = [fn newArgumentEncoderWithBufferIndex:0];
    CHECK(args && args.encodedLength, @"argument encoder");
    id<MTLBuffer> table = [d newBufferWithLength:args.encodedLength options:MTLResourceStorageModeShared];
    id<MTLBuffer> input = [d newBufferWithLength:256 options:MTLResourceStorageModeShared];
    id<MTLBuffer> output = [d newBufferWithLength:256 options:MTLResourceStorageModeShared];
    CHECK(table && input && output, @"baseline allocation");
    *(uint32_t *)input.contents = 35;
    *(uint32_t *)output.contents = 0;
    [args setArgumentBuffer:table offset:0];
    [args setBuffer:input offset:0 atIndex:0];
    id<MTLCommandQueue> queue = [d newCommandQueue];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
    CHECK(e, @"baseline encoder");
    [e setComputePipelineState:pipeline];
    [e setBuffer:table offset:0 atIndex:0];
    [e setBuffer:output offset:0 atIndex:1];
    [e useResource:input usage:MTLResourceUsageRead];
    [e dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)];
    [e endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    CHECK(cb.status == MTLCommandBufferStatusCompleted, cb.error);
    CHECK(*(uint32_t *)output.contents == 42, @"flat argument buffer read");
    NSLog(@"PASS: single-level argument buffer");
    return 0;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> d = MTLCreateSystemDefaultDevice();
        CHECK(d, @"No Metal device");
        NSLog(@"%@ | Tier %d | Mac2 %d | Barycentrics %d", d.name,
              d.argumentBuffersSupport == MTLArgumentBuffersTier2 ? 2 : 1,
              [d supportsFamily:MTLGPUFamilyMac2], d.supportsShaderBarycentricCoordinates);
        if (baseline(d)) return 1;
        if (d.argumentBuffersSupport != MTLArgumentBuffersTier2) {
            NSLog(@"Guest driver reports Tier 1. Tier 2 dispatch skipped.");
            return 2;
        }
        NSString *src =
            @"#include <metal_stdlib>\nusing namespace metal;\n"
             "struct Leaf { device uint *data; };\n"
             "struct Root { device Leaf *leaf; };\n"
             "kernel void build(device Root &root [[buffer(0)]], device Leaf &leaf [[buffer(1)]],"
             " device uint *input [[buffer(2)]]) { leaf.data = input; root.leaf = &leaf; }\n"
             "kernel void readTree(device Root &root [[buffer(0)]], device uint *out [[buffer(1)]])"
             " { out[0] = root.leaf->data[0] + 7u; }\n";
        NSError *error = nil;
        MTLCompileOptions *opts = [MTLCompileOptions new];
        opts.languageVersion = MTLLanguageVersion3_0;
        id<MTLLibrary> lib = [d newLibraryWithSource:src options:opts error:&error];
        CHECK(lib, error);
        id<MTLComputePipelineState> build = [d newComputePipelineStateWithFunction:[lib newFunctionWithName:@"build"] error:&error];
        CHECK(build, error);
        id<MTLComputePipelineState> read = [d newComputePipelineStateWithFunction:[lib newFunctionWithName:@"readTree"] error:&error];
        CHECK(read, error);
        id<MTLBuffer> buffers[4];
        for (unsigned i = 0; i < 4; ++i) {
            buffers[i] = [d newBufferWithLength:256 options:MTLResourceStorageModeShared];
            CHECK(buffers[i], @"allocation");
        }
        *(uint32_t *)buffers[2].contents = 35;
        *(uint32_t *)buffers[3].contents = 0;
        id<MTLCommandQueue> queue = [d newCommandQueue];
        for (int pass = 0; pass < 2; ++pass) {
            id<MTLCommandBuffer> cb = [queue commandBuffer];
            id<MTLComputeCommandEncoder> e = [cb computeCommandEncoder];
            CHECK(e, @"compute encoder");
            [e setComputePipelineState:pass ? read : build];
            [e setBuffer:buffers[0] offset:0 atIndex:0];
            if (pass) {
                [e useResource:buffers[1] usage:MTLResourceUsageRead];
                [e useResource:buffers[2] usage:MTLResourceUsageRead];
                [e setBuffer:buffers[3] offset:0 atIndex:1];
            } else {
                [e setBuffer:buffers[1] offset:0 atIndex:1];
                [e setBuffer:buffers[2] offset:0 atIndex:2];
            }
            [e dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)];
            [e endEncoding];
            [cb commit];
            [cb waitUntilCompleted];
            CHECK(cb.status == MTLCommandBufferStatusCompleted, cb.error);
        }
        // Querying these before dispatch can hide missing GPU-only residency.
        uint64_t leaf = buffers[1].gpuAddress, input = buffers[2].gpuAddress;
        CHECK(leaf && input, @"missing GPU addresses");
        CHECK(*(uint64_t *)buffers[0].contents == leaf, @"root address mismatch");
        CHECK(*(uint64_t *)buffers[1].contents == input, @"leaf address mismatch");
        uint32_t value = *(uint32_t *)buffers[3].contents;
        NSLog(@"Indirect read %u (expected 42)", value);
        CHECK(value == 42, @"incorrect GPU result");
        NSLog(@"PASS: nested argument buffers");
    }
    return 0;
}
OBJC
xcrun clang -arch arm64 -fobjc-arc -mmacosx-version-min=13.0 -framework Foundation -framework Metal "$tmp/test.m" -o "$tmp/test"
if [[ ${1:-} == --compile-only ]]; then cp "$tmp/test" "$2"; exit 0; fi
"$tmp/test" 2>&1 | tee "$(mktemp "$HOME/Downloads/Henge-Metal.XXXXXXXX")"
