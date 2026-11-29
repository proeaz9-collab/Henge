#ifndef HENGEVM_TEST_METAL_TIER2_SHADER_H
#define HENGEVM_TEST_METAL_TIER2_SHADER_H

/* Copy each reference on the GPU. The second kernel uses the copied sampler
   to interpolate the two texels and writes through the copied buffer address. */
static NSString *const hv_metal_tier2_source =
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

#define HV_METAL_TIER2_EXPECTED_WORD 0x31415980u

#endif
