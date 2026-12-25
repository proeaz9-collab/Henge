// What this Mac's GPU offers Blender: the Metal answers Blender checks, and the OpenGL renderers there are.
// "probe encoder" also makes an argument encoder, which some paravirtual drivers abort on.
#define GL_SILENCE_DEPRECATION
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl3.h>
#include <stdio.h>
#include <string.h>

static void gl(const char *name, CGLPixelFormatAttribute extra, CGLPixelFormatAttribute value) {
    CGLPixelFormatAttribute want[] = {kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL3_Core, extra, value, 0};
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    CGLContextObj context = NULL;
    CGLError error = CGLChoosePixelFormat(want, &format, &count);
    if (!error && format) error = CGLCreateContext(format, NULL, &context);
    if (error || !context) {
        printf("OpenGL %s: none (%s)\n", name, CGLErrorString(error));
        return;
    }
    CGLSetCurrentContext(context);
    printf("OpenGL %s: %s, %s\n", name, glGetString(GL_RENDERER), glGetString(GL_VERSION));
}

int main(int argc, char **argv) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) printf("Metal: no device\n");
        else
            printf("Metal: %s, argument buffers tier %d, Mac2 %d, barycentrics %d\n", device.name.UTF8String,
                   (int)device.argumentBuffersSupport + 1, [device supportsFamily:MTLGPUFamilyMac2],
                   device.supportsShaderBarycentricCoordinates);
        if (argc > 1 && !strcmp(argv[1], "encoder")) {
            MTLArgumentDescriptor *sampler = [MTLArgumentDescriptor argumentDescriptor];
            sampler.dataType = MTLDataTypeSampler;
            sampler.arrayLength = 32;
            id<MTLArgumentEncoder> encoder = [device newArgumentEncoderWithArguments:@[sampler]];
            printf("Metal argument encoder: %s, %lu bytes\n", encoder ? "made" : "nil", (unsigned long)encoder.encodedLength);
            return 0;
        }
        gl("accelerated", kCGLPFAAccelerated, 0);
        gl("software", kCGLPFARendererID, (CGLPixelFormatAttribute)kCGLRendererGenericFloatID);
    }
    return 0;
}
