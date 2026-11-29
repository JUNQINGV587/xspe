/* SPDX-License-Identifier: GPL-3.0-or-later */
/* sdmgen's allocation, files and growing buffers */
#include "sdmgen.h"
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

void* sd_alloc(size_t size) {
    void* p = calloc(1, size ? size : 1);
    if (!p) {
        fprintf(stderr, "sdmgen: out of memory for %lu bytes\n", (unsigned long)size);
        exit(1);
    }
    return p;
}

char* sd_dupn(const char* s, size_t n) {
    char* d = (char*)sd_alloc(n + 1);
    memcpy(d, s, n);
    return d;
}

char* sd_dup(const char* s) { return sd_dupn(s, strlen(s)); }

char* sd_read(const char* path, size_t* size) {
    FILE* f = fopen(path, "rb");
    long n;
    char* text;
    size_t w = 0, r;
    if (!f) {
        fprintf(stderr, "sdmgen: cannot open %s\n", path);
        exit(1);
    }
    if (fseek(f, 0, SEEK_END) || (n = ftell(f)) < 0 || fseek(f, 0, SEEK_SET)) {
        fprintf(stderr, "sdmgen: cannot size %s\n", path);
        exit(1);
    }
    text = (char*)sd_alloc((size_t)n + 1);
    if (fread(text, 1, (size_t)n, f) != (size_t)n) {
        fprintf(stderr, "sdmgen: cannot read %s\n", path);
        exit(1);
    }
    fclose(f);
    /* CRLF line ends read as LF */
    for (r = 0; r < (size_t)n; ++r)
        if (text[r] != '\r' || r + 1 >= (size_t)n || text[r + 1] != '\n') text[w++] = text[r];
    text[w] = 0;
    *size = w;
    return text;
}

void buf_add(Buf* b, const char* s, size_t n) {
    if (b->n + n + 1 > b->cap) {
        b->cap = (b->n + n + 1) * 2;
        b->s = (char*)realloc(b->s, b->cap);
        if (!b->s) {
            fprintf(stderr, "sdmgen: out of memory\n");
            exit(1);
        }
    }
    memcpy(b->s + b->n, s, n);
    b->n += n;
    b->s[b->n] = 0;
}

void buf_str(Buf* b, const char* s) { buf_add(b, s, strlen(s)); }

void buf_fmt(Buf* b, const char* fmt, ...) {
    va_list ap;
    char small[512];
    int n;
    va_start(ap, fmt);
    n = vsnprintf(small, sizeof small, fmt, ap);
    va_end(ap);
    if (n < 0) {
        fprintf(stderr, "sdmgen: cannot format\n");
        exit(1);
    }
    if ((size_t)n < sizeof small) {
        buf_add(b, small, (size_t)n);
        return;
    }
    {
        char* big = (char*)sd_alloc((size_t)n + 1);
        va_start(ap, fmt);
        vsnprintf(big, (size_t)n + 1, fmt, ap);
        va_end(ap);
        buf_add(b, big, (size_t)n);
        free(big);
    }
}

int buf_write(const Buf* b, const char* path) {
    FILE* f = fopen(path, "wb");
    if (!f || (b->n && fwrite(b->s, 1, b->n, f) != b->n) || fclose(f)) {
        fprintf(stderr, "sdmgen: cannot write %s\n", path);
        return 1;
    }
    return 0;
}
