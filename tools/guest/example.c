/* Independent client of the Mesa runtime. See OPENGL.txt for the link command. */
#include <GL/osmesa.h>
#include <stdio.h>

int main(void) {
    const int attr[] = {
        OSMESA_FORMAT, OSMESA_RGBA, OSMESA_PROFILE, OSMESA_CORE_PROFILE,
        OSMESA_CONTEXT_MAJOR_VERSION, 3, OSMESA_CONTEXT_MINOR_VERSION, 3, 0
    };
    OSMesaContext ctx = OSMesaCreateContextAttribs(attr, NULL);
    if (!ctx) return 1;
    unsigned char rgba[16 * 16 * 4] = {0};
    if (!OSMesaMakeCurrent(ctx, rgba, GL_UNSIGNED_BYTE, 16, 16)) {
        OSMesaDestroyContext(ctx);
        return 1;
    }
    printf("OpenGL %s on %s\n", glGetString(GL_VERSION), glGetString(GL_RENDERER));
    glClearColor(0.0f, 1.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glFinish();
    int ok = glGetError() == GL_NO_ERROR;
    for (int i = 0; i < 16 * 16; i++)
        ok &= rgba[4*i] == 0 && rgba[4*i+1] == 255 && rgba[4*i+2] == 0 && rgba[4*i+3] == 255;
    OSMesaDestroyContext(ctx);
    puts(ok ? "PASS" : "Unexpected color");
    return ok ? 0 : 1;
}
