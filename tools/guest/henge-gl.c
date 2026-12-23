/* Desktop GL in the macOS guest. Load either Apple's OpenGL.framework or an
   OSMesa library in a fresh process. Never mix dispatch tables between them.
   Also builds on Linux so CI can exercise the software path with real shaders. */
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 480, H = 320, RGBA = 0x1908, BYTE_U = 0x1401 };
static unsigned char pixels[H][W][4];
static unsigned char default_target[4];
static void *library, *context;
static void (*mesa_destroy)(void *);
static int (*cgl_destroy)(void *), (*cgl_current)(void *);
static void (*(*mesa_proc)(const char *))(void);

static void cleanup(void) {
    if (!context) return;
    if (mesa_destroy) mesa_destroy(context);
    else { cgl_current(NULL); cgl_destroy(context); }
}

static void *symbol(const char *name) {
    void *p = dlsym(library, name);
    if (!p) { fprintf(stderr, "Missing %s\n", name); exit(1); }
    return p;
}

static void *gl_proc(const char *name) {
    if (mesa_proc) {
        void *p = (void *)mesa_proc(name);
        if (p) return p;
    }
    return symbol(name);
}

static int start_mesa(const char *path, int compat) {
    library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!library) { fprintf(stderr, "%s\n", dlerror()); return 0; }
    void *(*create)(const int *, void *) = symbol("OSMesaCreateContextAttribs");
    unsigned char (*bind)(void *, void *, unsigned, int, int) = symbol("OSMesaMakeCurrent");
    mesa_destroy = symbol("OSMesaDestroyContext");
    mesa_proc = symbol("OSMesaGetProcAddress");
    /* OSMesa context attributes are minimums. Report only the version returned by GL. */
    enum { FORMAT=0x22, DEPTH=0x30, STENCIL=0x31, PROFILE=0x33, CORE=0x34, COMPAT=0x35,
           MAJOR=0x36, MINOR=0x37 };
    const int attrs[] = { FORMAT, RGBA, DEPTH, 24, STENCIL, 8, PROFILE, compat ? COMPAT : CORE,
                          MAJOR, compat ? 2 : 3, MINOR, compat ? 1 : 2, 0 };
    context = create(attrs, NULL);
    return context && bind(context, default_target, BYTE_U, 1, 1);
}

static int start_mac(void) {
    library = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_NOW | RTLD_LOCAL);
    if (!library) { fprintf(stderr, "%s\n", dlerror()); return 0; }
    int (*choose)(const int *, void **, int *) = symbol("CGLChoosePixelFormat");
    int (*create)(void *, void *, void **) = symbol("CGLCreateContext");
    int (*release_format)(void *) = symbol("CGLDestroyPixelFormat");
    cgl_destroy = symbol("CGLDestroyContext");
    cgl_current = symbol("CGLSetCurrentContext");
    enum { PROFILE=99, CORE_41=0x4100, CORE_32=0x3200, ACCELERATED=73, ALLOW_OFFLINE=96 };
    const int profiles[] = {CORE_41, CORE_32};
    for (int i=0; i<2; ++i) {
        for (int accelerated=1; accelerated>=0; --accelerated) {
            const int attrs[] = { PROFILE, profiles[i], ALLOW_OFFLINE, accelerated ? ACCELERATED : 0, 0 };
            int count = 0;
            void *format = NULL;
            if (choose(attrs, &format, &count) || !format) continue;
            void *candidate = NULL;
            int result = create(format, NULL, &candidate);
            release_format(format);
            if (result || !candidate) continue;
            if (!cgl_current(candidate)) { context = candidate; return 1; }
            cgl_destroy(candidate);
        }
    }
    return 0;
}

/* Resolve a small set for the renderer. Applications linking OSMesa have
   access to its full API, independent of what this tool exercises. */
#define GL(ret, name, args) ret (*name) args = gl_proc("gl" #name)
static unsigned shader(unsigned kind, const char *source) {
    GL(unsigned, CreateShader, (unsigned));
    GL(void, ShaderSource, (unsigned, int, const char *const *, const int *));
    GL(void, CompileShader, (unsigned));
    GL(void, GetShaderiv, (unsigned, unsigned, int *));
    GL(void, GetShaderInfoLog, (unsigned, int, int *, char *));
    unsigned s = CreateShader(kind);
    ShaderSource(s, 1, &source, NULL);
    CompileShader(s);
    int ok = 0;
    GetShaderiv(s, 0x8B81, &ok);
    if (!ok) {
        char log[2048] = {0};
        GetShaderInfoLog(s, sizeof log, NULL, log);
        fprintf(stderr, "GLSL compile failed\n%s\n", log);
        exit(1);
    }
    return s;
}

static const char vertex[] =
    "#version 150\n"
    "out vec2 uv; void main() {\n"
    " uv=vec2((gl_VertexID<<1)&2,gl_VertexID&2); gl_Position=vec4(uv*2.0-1.0,0,1); }\n";
static const char reference[] =
    "#version 150\n"
    "in vec2 uv; out vec4 color; void main() { color=vec4(uv,0.25,1.0); }\n";

static int render(const char *fragment) {
    GL(const unsigned char *, GetString, (unsigned));
    GL(unsigned, GetError, (void));
    GL(unsigned, CreateProgram, (void));
    GL(void, AttachShader, (unsigned, unsigned));
    GL(void, LinkProgram, (unsigned));
    GL(void, GetProgramiv, (unsigned, unsigned, int *));
    GL(void, GetProgramInfoLog, (unsigned, int, int *, char *));
    GL(void, UseProgram, (unsigned));
    GL(void, GenVertexArrays, (int, unsigned *));
    GL(void, BindVertexArray, (unsigned));
    GL(void, GenFramebuffers, (int, unsigned *));
    GL(void, BindFramebuffer, (unsigned, unsigned));
    GL(void, GenTextures, (int, unsigned *));
    GL(void, BindTexture, (unsigned, unsigned));
    GL(void, TexImage2D, (unsigned, int, int, int, int, int, unsigned, unsigned, const void *));
    GL(void, FramebufferTexture2D, (unsigned, unsigned, unsigned, unsigned, int));
    GL(unsigned, CheckFramebufferStatus, (unsigned));
    GL(void, Viewport, (int, int, int, int));
    GL(void, DrawArrays, (unsigned, int, int));
    GL(void, ReadPixels, (int, int, int, int, unsigned, unsigned, void *));
    const unsigned char *version = GetString(0x1F02), *renderer = GetString(0x1F01);
    const unsigned char *glsl = GetString(0x8B8C);
    if (!version || !renderer || !glsl) return 0;
    printf("OpenGL %s\nRenderer: %s\nGLSL: %s\n", version, renderer, glsl);
    unsigned program = CreateProgram();
    AttachShader(program, shader(0x8B31, vertex));
    AttachShader(program, shader(0x8B30, fragment));
    LinkProgram(program);
    int ok = 0;
    GetProgramiv(program, 0x8B82, &ok);
    if (!ok) {
        char log[2048] = {0};
        GetProgramInfoLog(program, sizeof log, NULL, log);
        fprintf(stderr, "GLSL link failed\n%s\n", log);
        return 0;
    }
    enum { FRAMEBUFFER=0x8D40, TEX=0x0DE1, COLOR0=0x8CE0, RGBA8=0x8058, TRIANGLES=4 };
    unsigned vao, fbo, tex;
    GenVertexArrays(1, &vao);
    BindVertexArray(vao);
    GenFramebuffers(1, &fbo);
    BindFramebuffer(FRAMEBUFFER, fbo);
    GenTextures(1, &tex);
    BindTexture(TEX, tex);
    TexImage2D(TEX, 0, RGBA8, W, H, 0, RGBA, BYTE_U, NULL);
    FramebufferTexture2D(FRAMEBUFFER, COLOR0, TEX, tex, 0);
    if (CheckFramebufferStatus(FRAMEBUFFER) != 0x8CD5) return 0;
    Viewport(0, 0, W, H);
    UseProgram(program);
    DrawArrays(TRIANGLES, 0, 3);
    ReadPixels(0, 0, W, H, RGBA, BYTE_U, pixels);
    unsigned err = GetError();
    if (err) { fprintf(stderr, "GL error 0x%x\n", err); return 0; }
    if (fragment != reference) return 1;
    for (int y=0; y<H; ++y) for (int x=0; x<W; ++x) {
        const unsigned char *p = pixels[y][x];
        if (abs(p[0]-255*x/W)>2 || abs(p[1]-255*y/H)>2 || abs(p[2]-64)>1 || p[3]!=255) {
            fprintf(stderr, "Unexpected pixel at %d,%d\n", x, y);
            return 0;
        }
    }
    printf("PASS: shaders, RGBA8 framebuffer and %d pixels verified\n", W*H);
    return 1;
}

/* Bottom-up 24-bit BMP. Both supported architectures are little endian.
   W is a multiple of four, so a row needs no padding. */
static int save(const char *path) {
    const uint32_t size = W * H * 3;
    uint32_t header[] = {54+size, 0, 54, 40, W, H, (24u<<16)|1, 0, size, 0, 0, 0, 0};
    FILE *out = fopen(path, "wb");
    if (!out) { perror(path); return 0; }
    int ok = fwrite("BM",1,2,out)==2 && fwrite(header,sizeof header,1,out)==1;
    for (int y=0; y<H && ok; ++y) {
        unsigned char row[W*3];
        for (int x=0; x<W; ++x) for (int k=0; k<3; ++k) row[3*x+k]=pixels[y][x][2-k];
        ok = fwrite(row, sizeof row, 1, out)==1;
    }
    return fclose(out)==0 && ok;
}

int main(int argc, char **argv) {
    if (argc < 2 || argc > 4) {
        fprintf(stderr, "Usage: henge-gl native|mesa|compat [output.bmp [fragment.glsl]]\n");
        return 2;
    }
    atexit(cleanup);
    const char *driver = getenv("HENGE_OSMESA");
    int compat = !strcmp(argv[1], "compat");
    if (!strcmp(argv[1], "native")) {
        if (!start_mac()) { fprintf(stderr, "No usable macOS core context\n"); return 1; }
    } else if (compat || !strcmp(argv[1], "mesa")) {
        if (!driver || !start_mesa(driver, compat)) { fprintf(stderr, "Cannot start OSMesa\n"); return 1; }
    } else return 2;
    const char *fragment = reference;
    static char source[1024*1024+1];
    if (argc == 4) {
        FILE *in = fopen(argv[3], "rb");
        if (!in) { perror(argv[3]); return 1; }
        size_t n = fread(source, 1, sizeof source, in);
        int ok = !ferror(in) && n>0 && n<sizeof source && !memchr(source, 0, n);
        fclose(in);
        if (!ok) { fprintf(stderr, "Expected up to 1 MiB of GLSL text\n"); return 1; }
        fragment = source;
    }
    if (!render(fragment)) { fprintf(stderr, "OpenGL draw failed\n"); return 1; }
    return argc > 2 && !save(argv[2]) ? 1 : 0;
}
