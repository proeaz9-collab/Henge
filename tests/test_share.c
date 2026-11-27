#include "share.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static void check(int ok, const char *what) {
    if (!ok) {
        fprintf(stderr, "FAIL: %s\n", what);
        exit(1);
    }
}

static int open_connection(const char *path) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    check(fd >= 0 && strlen(path) < sizeof addr.sun_path, "socket");
    strcpy(addr.sun_path, path);
    check(connect(fd, (struct sockaddr *)&addr, sizeof addr) == 0, "connect");
    return fd;
}

static void write_all(int fd, const void *data, size_t n) {
    const unsigned char *p = data;
    while (n) {
        ssize_t len = write(fd, p, n);
        if (len < 0 && errno == EINTR) continue;
        check(len > 0, "write request");
        p += len;
        n -= (size_t)len;
    }
}

static void send_text(int fd, const char *s) {
    write_all(fd, s, strlen(s));
}

static void read_all(int fd, char *out, size_t cap) {
    size_t used = 0;
    while (used + 1 < cap) {
        ssize_t n = read(fd, out + used, cap - used - 1);
        if (n < 0 && errno == EINTR) continue;
        check(n >= 0, "read response");
        if (!n) {
            out[used] = 0;
            close(fd);
            return;
        }
        used += (size_t)n;
    }
    check(0, "response too large");
}

static void check_put_and_get(const char *response, const char *expected) {
    check(strncmp(response, "HTTP/1.1 201 ", 13) == 0, "PUT created the file");
    const char *next = strstr(response, "\r\n\r\n");
    check(next && strncmp(next + 4, "HTTP/1.1 200 ", 13) == 0, "following GET starts at the correct byte");
    const char *body = strstr(next + 4, "\r\n\r\n");
    check(body && strcmp(body + 4, expected) == 0, "following GET returned exact file contents");
}

int main(void) {
    alarm(15);
    char dir[] = "/tmp/henge-share-XXXXXX";
    check(mkdtemp(dir) != NULL, "temporary folder");
    char path[128];
    snprintf(path, sizeof path, "%s/socket", dir);
    check(hv_share_start(dir, path, NULL) == 0, "start share");
    char response[4096];

    int fd = open_connection(path);
    send_text(fd, "PUT /fixed HTTP/1.1\r");
    usleep(2000);
    send_text(fd, "\nContent-Length: 8\r\n\r\nab\r\n\r\ncd"
                  "GET /fixed HTTP/1.1\r\nConnection: close\r\n\r\n");
    read_all(fd, response, sizeof response);
    check_put_and_get(response, "ab\r\n\r\ncd");

    fd = open_connection(path);
    send_text(fd, "PUT /chunked HTTP/1.1\r\nTransfer-Encoding: chunked\r\nExpect: 100-continue\r\n\r\n");
    static const char interim[] = "HTTP/1.1 100 Continue\r\n\r\n";
    size_t used = 0;
    while (used < sizeof interim - 1) {
        ssize_t n = read(fd, response + used, sizeof interim - 1 - used);
        if (n < 0 && errno == EINTR) continue;
        check(n > 0, "read interim response");
        used += (size_t)n;
    }
    check(memcmp(response, interim, sizeof interim - 1) == 0, "continue arrives before the body");
    send_text(fd, "3\r\nabc\r\n4\r\ndefg\r\n0\r\nX-Trailer: value\r\n\r\n"
                  "GET /chunked HTTP/1.1\r\nConnection: close\r\n\r\n");
    read_all(fd, response, sizeof response);
    check_put_and_get(response, "abcdefg");

    fd = open_connection(path);
    static unsigned char large[384 * 1024];
    for (size_t i = 0; i < sizeof large; i++) large[i] = (unsigned char)(i ^ 0x5a);
    snprintf(response, sizeof response, "PUT /large HTTP/1.1\r\nContent-Length: %zu\r\nConnection: close\r\n\r\n", sizeof large);
    send_text(fd, response);
    write_all(fd, large, sizeof large);
    read_all(fd, response, sizeof response);
    check(strncmp(response, "HTTP/1.1 201 ", 13) == 0, "large PUT status");

    char file[128];
    snprintf(file, sizeof file, "%s/large", dir);
    FILE *fp = fopen(file, "rb");
    check(fp != NULL, "open large upload");
    static unsigned char contents[sizeof large];
    check(fread(contents, 1, sizeof contents, fp) == sizeof contents && fgetc(fp) == EOF
          && !ferror(fp) && memcmp(contents, large, sizeof contents) == 0, "large PUT file bytes");
    fclose(fp);
    unlink(file);
    snprintf(file, sizeof file, "%s/fixed", dir);
    unlink(file);
    snprintf(file, sizeof file, "%s/chunked", dir);
    unlink(file);
    unlink(path);
    rmdir(dir);
    puts("PASS share fixed, chunked and large bodies");
    return 0;
}
