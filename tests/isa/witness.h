/* SPDX-License-Identifier: GPL-3.0-or-later */
/* witness.h: what the field witnesses of the GPU ISAs share (sm53/witness.c, sm86/nak.c): a file read whole, a text
   without its blanks, and a field's place in an encoding of a generated enc.lisp. Each witness checks claims about
   field places against an independent source, which it reads as facts only. */
#ifndef XSPE_TESTS_ISA_WITNESS_H
#define XSPE_TESTS_ISA_WITNESS_H

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline char* slurp(const char* path) {
    FILE* f = fopen(path, "rb");
    char* s;
    long n;
    if (!f) {
        fprintf(stderr, "witness: cannot read %s\n", path);
        exit(2);
    }
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    s = malloc((size_t)n + 1);
    if (!s || fread(s, 1, (size_t)n, f) != (size_t)n) exit(2);
    s[n] = 0;
    fclose(f);
    return s;
}

/* the N bytes of S without spaces and tabs (and, with LINES, without line ends), in a new string */
static inline char* squeeze_text(const char* s, size_t n, int lines) {
    char* o = malloc(n + 1);
    size_t k = 0, i;
    for (i = 0; i < n; i++)
        if (s[i] != ' ' && s[i] != '\t' && !(lines && (s[i] == '\n' || s[i] == '\r'))) o[k++] = s[i];
    o[k] = 0;
    return o;
}
static inline char* squeeze(const char* s, size_t n) { return squeeze_text(s, n, 0); }

/* the bit and width of FIELD in the pattern of encoding ENC, written (DEF ENC "pattern" ...) in the enc.lisp text
   LISP with words of BITS bits; 0 when found */
static inline int enc_field(const char* lisp, const char* def, int bits, const char* enc, const char* field, int* lo,
                     int* width) {
    char key[96];
    const char *p, *q;
    int bit = bits;
    snprintf(key, sizeof key, "(%s %s \"", def, enc);
    p = strstr(lisp, key);
    if (!p) return 1;
    p += strlen(key);
    for (q = p; *q && *q != '"'; q++) {
        if (*q == ' ') continue;
        if (*q == '0' || *q == '1' || *q == '.') {
            bit--;
            continue;
        }
        {
            const char* colon = strchr(q, ':');
            int n = atoi(colon + 1);
            bit -= n;
            if ((size_t)(colon - q) == strlen(field) && !strncmp(q, field, strlen(field))) {
                *lo = bit;
                *width = n;
                return 0;
            }
            q = colon + 1;
            while (q[1] >= '0' && q[1] <= '9') q++;
        }
    }
    return 1;
}

#endif
