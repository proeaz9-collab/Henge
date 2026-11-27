/* Use only the entry points that a Mac app finds through Henge's loader. */
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

#define CHECK(condition) do { \
    if (!(condition)) { fprintf(stderr, "FAIL OpenGL line %d: %s\n", __LINE__, #condition); return 1; } \
} while (0)
#define LOAD_AS(function, name) \
    __typeof__(&function) p##name = (__typeof__(&function))dlsym(gl, #name); \
    CHECK(p##name)
#define LOAD(name) LOAD_AS(name, name)

int main(void) {
    void *gl = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_NOW);
    CHECK(gl);
    void *bare = dlopen("libGL.dylib", RTLD_NOW);
    void *system = dlopen("/usr/lib/libGL.dylib", RTLD_NOW);
    CHECK(bare == gl && system == gl);
    CHECK(dlclose(bare) == 0 && dlclose(system) == 0);
    CHECK(dlsym(gl, "glHengeMissingForTest") == NULL && dlerror());

    LOAD(CGLChoosePixelFormat); LOAD(CGLCreateContext); LOAD(CGLDestroyPixelFormat);
    LOAD(CGLSetCurrentContext); LOAD(CGLDestroyContext);
    const CGLPixelFormatAttribute attributes[] = {kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute)kCGLOGLPVersion_GL4_Core, 0};
    CGLPixelFormatObj format = NULL;
    CGLContextObj context = NULL;
    GLint count = 0;
    CHECK(pCGLChoosePixelFormat(attributes, &format, &count) == 0 && count > 0);
    CHECK(pCGLCreateContext(format, NULL, &context) == 0 && context);
    CHECK(pCGLDestroyPixelFormat(format) == 0);
    CHECK(pCGLSetCurrentContext(context) == 0);

    LOAD(glGetString); LOAD(glGetIntegerv); LOAD(glGetError);
    LOAD(glGetStringi);
    LOAD(glGenVertexArrays); LOAD(glBindVertexArray); LOAD(glIsVertexArray); LOAD(glDeleteVertexArrays);
    LOAD_AS(glBindVertexArray, glBindVertexArrayAPPLE);
    LOAD(glGenBuffers); LOAD(glBindBuffer); LOAD(glBufferData); LOAD(glDeleteBuffers);
    LOAD(glEnableVertexAttribArray); LOAD(glVertexAttribPointer);
    LOAD_AS(glVertexAttribDivisor, glVertexAttribDivisorARB);
    LOAD(glDrawArraysInstanced); LOAD_AS(glDrawElementsInstanced, glDrawElementsInstancedARB);
    LOAD(glGenFramebuffers); LOAD(glBindFramebuffer); LOAD(glCheckFramebufferStatus); LOAD(glDeleteFramebuffers);
    LOAD(glGenRenderbuffers); LOAD(glBindRenderbuffer); LOAD(glRenderbufferStorage);
    LOAD(glFramebufferRenderbuffer); LOAD(glDeleteRenderbuffers);
    LOAD(glCreateShader); LOAD(glShaderSource); LOAD(glCompileShader); LOAD(glGetShaderiv); LOAD(glDeleteShader);
    LOAD(glCreateProgram); LOAD(glAttachShader); LOAD(glBindAttribLocation); LOAD(glLinkProgram);
    LOAD(glGetProgramiv); LOAD(glUseProgram); LOAD(glDeleteProgram);
    LOAD(glViewport); LOAD(glClearColor); LOAD(glClear); LOAD(glReadPixels);
    LOAD(glMapBufferRange); LOAD(glUnmapBuffer);
    LOAD(glGenSamplers); LOAD(glBindSampler); LOAD(glSamplerParameteri); LOAD(glGetSamplerParameteriv); LOAD(glDeleteSamplers);
    LOAD(glFenceSync); LOAD(glClientWaitSync); LOAD(glDeleteSync);
    LOAD(glReadBuffer); LOAD_AS(glDrawBuffers, glDrawBuffersARB);
    LOAD_AS(glRenderbufferStorageMultisample, glRenderbufferStorageMultisampleEXT);
    LOAD_AS(glBlitFramebuffer, glBlitFramebufferEXT); LOAD(glClearBufferfv);

    GLuint vao = 0;
    pglGenVertexArrays(1, &vao);
    CHECK(vao);
    pglBindVertexArrayAPPLE(vao);
    CHECK(pglIsVertexArray(vao));
    GLint bound = 0;
    pglGetIntegerv(GL_VERTEX_ARRAY_BINDING, &bound);
    CHECK((GLuint)bound == vao);

    const GLfloat vertices[] = {-0.3f, -0.8f, 0.3f, -0.8f, 0.f, 0.8f};
    const GLfloat offsets[] = {-0.5f, 0.5f};
    const GLushort indices[] = {0, 1, 2};
    GLuint buffers[3];
    pglGenBuffers(3, buffers);
    pglBindBuffer(GL_ARRAY_BUFFER, buffers[0]);
    pglBufferData(GL_ARRAY_BUFFER, sizeof vertices, NULL, GL_STATIC_DRAW);
    void *mapped = pglMapBufferRange(GL_ARRAY_BUFFER, 0, sizeof vertices, GL_MAP_WRITE_BIT);
    CHECK(mapped);
    memcpy(mapped, vertices, sizeof vertices);
    CHECK(pglUnmapBuffer(GL_ARRAY_BUFFER));
    pglVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, NULL);
    pglEnableVertexAttribArray(0);
    pglBindBuffer(GL_ARRAY_BUFFER, buffers[1]);
    pglBufferData(GL_ARRAY_BUFFER, sizeof offsets, offsets, GL_STATIC_DRAW);
    pglVertexAttribPointer(1, 1, GL_FLOAT, GL_FALSE, 0, NULL);
    pglEnableVertexAttribArray(1);
    pglVertexAttribDivisorARB(1, 1);
    pglBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffers[2]);
    pglBufferData(GL_ELEMENT_ARRAY_BUFFER, sizeof indices, indices, GL_STATIC_DRAW);

    CHECK(pglGetString(GL_VERSION));
    CHECK(pglGetStringi(GL_EXTENSIONS, 0));
    GLuint sampler = 0;
    pglGenSamplers(1, &sampler);
    pglBindSampler(0, sampler);
    pglSamplerParameteri(sampler, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    pglGetSamplerParameteriv(sampler, GL_TEXTURE_MIN_FILTER, &bound);
    CHECK(bound == GL_NEAREST);
    pglBindSampler(0, 0);
    pglDeleteSamplers(1, &sampler);

    const char *header = "/* Shader header\n#version 120\n*/\n#version 330 core\n";
    const char *vertex_source[] = {header, "in vec2 pos; in float dx; void main() { gl_Position = vec4(pos + vec2(dx, 0), 0, 1); }"};
    const char *fragment_source[] = {header, "out vec4 color; void main() { color = vec4(1, 0, 0, 1); }"};
    GLuint vertex = pglCreateShader(GL_VERTEX_SHADER), fragment = pglCreateShader(GL_FRAGMENT_SHADER);
    GLint ok = 0;
    pglShaderSource(vertex, 2, vertex_source, NULL);
    pglCompileShader(vertex);
    pglGetShaderiv(vertex, GL_COMPILE_STATUS, &ok);
    CHECK(ok);
    pglShaderSource(fragment, 2, fragment_source, NULL);
    pglCompileShader(fragment);
    pglGetShaderiv(fragment, GL_COMPILE_STATUS, &ok);
    CHECK(ok);
    GLuint program = pglCreateProgram();
    pglAttachShader(program, vertex);
    pglAttachShader(program, fragment);
    pglBindAttribLocation(program, 0, "pos");
    pglBindAttribLocation(program, 1, "dx");
    pglLinkProgram(program);
    pglGetProgramiv(program, GL_LINK_STATUS, &ok);
    CHECK(ok);
    pglUseProgram(program);

    GLuint fb = 0, rb = 0;
    pglGenFramebuffers(1, &fb);
    pglBindFramebuffer(GL_FRAMEBUFFER, fb);
    pglGenRenderbuffers(1, &rb);
    pglBindRenderbuffer(GL_RENDERBUFFER, rb);
    pglRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, 64, 32);
    pglFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, rb);
    CHECK(pglCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
    pglViewport(0, 0, 64, 32);
    pglClearColor(0, 0, 0, 1);
    for (int indexed = 0; indexed < 2; indexed++) {
        GLubyte pixels[64][4];
        pglClear(GL_COLOR_BUFFER_BIT);
        if (indexed) pglDrawElementsInstancedARB(GL_TRIANGLES, 3, GL_UNSIGNED_SHORT, NULL, 2);
        else pglDrawArraysInstanced(GL_TRIANGLES, 0, 3, 2);
        pglReadPixels(0, 16, 64, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        CHECK(pglGetError() == GL_NO_ERROR);
        CHECK(pixels[16][0] == 255 && pixels[48][0] == 255 && pixels[32][0] == 0);
    }

    GLuint msaa_fb = 0, msaa_rb = 0;
    GLint max_samples = 0;
    pglGetIntegerv(GL_MAX_SAMPLES, &max_samples);
    CHECK(max_samples >= 2);
    pglGenFramebuffers(1, &msaa_fb);
    pglBindFramebuffer(GL_FRAMEBUFFER, msaa_fb);
    pglGenRenderbuffers(1, &msaa_rb);
    pglBindRenderbuffer(GL_RENDERBUFFER, msaa_rb);
    pglRenderbufferStorageMultisampleEXT(GL_RENDERBUFFER, 2, GL_RGBA8, 64, 32);
    pglFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, msaa_rb);
    CHECK(pglCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE);
    const GLenum color = GL_COLOR_ATTACHMENT0;
    pglDrawBuffersARB(1, &color);
    pglReadBuffer(color);
    const GLfloat green[] = {0.f, 1.f, 0.f, 1.f};
    pglClearBufferfv(GL_COLOR, 0, green);
    pglBindFramebuffer(GL_DRAW_FRAMEBUFFER, fb);
    pglBlitFramebufferEXT(0, 0, 64, 32, 0, 0, 64, 32, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    GLsync fence = pglFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
    CHECK(fence);
    GLenum waited = pglClientWaitSync(fence, GL_SYNC_FLUSH_COMMANDS_BIT, 1000000000);
    CHECK(waited == GL_ALREADY_SIGNALED || waited == GL_CONDITION_SATISFIED);
    pglDeleteSync(fence);
    pglBindFramebuffer(GL_READ_FRAMEBUFFER, fb);
    GLubyte pixel[4];
    pglReadPixels(32, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    CHECK(pixel[0] == 0 && pixel[1] == 255 && pixel[2] == 0 && pglGetError() == GL_NO_ERROR);
    pglDeleteFramebuffers(1, &msaa_fb);
    pglDeleteRenderbuffers(1, &msaa_rb);
    pglDeleteFramebuffers(1, &fb);
    pglDeleteRenderbuffers(1, &rb);
    pglUseProgram(0);
    pglDeleteProgram(program);
    pglDeleteShader(vertex);
    pglDeleteShader(fragment);
    pglBindVertexArray(0);
    pglDeleteVertexArrays(1, &vao);
    CHECK(!pglIsVertexArray(vao));
    pglDeleteBuffers(3, buffers);
    CHECK(pglGetError() == GL_NO_ERROR);
    CHECK(pCGLSetCurrentContext(NULL) == 0 && pCGLDestroyContext(context) == 0 && dlclose(gl) == 0);
    puts("PASS OpenGL instancing, buffer maps, samplers, sync and multisample resolve");
    return 0;
}
