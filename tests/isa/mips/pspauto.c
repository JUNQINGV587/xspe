/* SPDX-License-Identifier: GPL-3.0-or-later
 * pspauto.c - what a PSP printed for two of pspautotests' VFPU programs ([PSPAUTOTESTS], read for facts:
 * the suite states no licence, so its files stay outside the tree), as Lisp cases for
 * tests/isa/mips/vfpufn.lisp and vfpurnd.lisp (tests mips_vfpufn and mips_vfpurnd).
 *
 * usage: pspauto EXACT.EXPECTED VRND.EXPECTED > cases.lisp
 *
 * From tests/cpu/vfpu/exact.expected, every line "XXXXXXXX: rcp R rsq R sqrt R sin R cos R nsin R asin R
 * exp2 R rexp2 R log2 R nrcp R" as (input rcp rsq sqrt sin cos nsin asin exp2 rexp2 log2 nrcp) in
 * *vfpu-exact*. From vrnd.expected, each section "-- seed S --" as (S (the 8 registers after VRNDS)
 * ((value the 8 registers) per VRNDI) (the next 40 values)) in *vfpu-rnd-cases*; the sections that are
 * not a seed's are left out. A line that does not read as its section's shape is an error naming it. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char* g_names[11] = {"rcp", "rsq", "sqrt", "sin", "cos", "nsin", "asin", "exp2", "rexp2", "log2", "nrcp"};

static void die(const char* what, const char* line) {
    fprintf(stderr, "pspauto: %s: %s\n", what, line);
    exit(1);
}

/* the 8-digit hex word at *P; *P past it; -1 when there is none */
static long hex8(const char** p) {
    char* end;
    unsigned long v;
    while (**p == ' ' || **p == '\t') (*p)++;
    v = strtoul(*p, &end, 16);
    if (end - *p != 8) return -1;
    *p = end;
    return (long)v;
}

static void exact(const char* path) {
    char line[1024];
    int n = 0;
    FILE* f = fopen(path, "r");
    if (!f) die("cannot read", path);
    printf("(defparameter *vfpu-exact*\n  '(");
    while (fgets(line, sizeof line, f)) {
        const char* p = line;
        long x = hex8(&p);
        int k;
        if (x < 0 || *p != ':') continue; /* the section headers */
        p++;
        printf("%s(#x%08lX", n++ ? "\n    " : "", x);
        for (k = 0; k < 11; k++) {
            long v;
            size_t len = strlen(g_names[k]);
            while (*p == ' ') p++;
            if (strncmp(p, g_names[k], len) != 0 || p[len] != ' ') die("not the function expected next", line);
            p += len;
            v = hex8(&p);
            if (v < 0) die("no 8-digit result", line);
            printf(" #x%08lX", v);
        }
        printf(")");
    }
    printf("))\n");
    fclose(f);
    if (n == 0) die("no input line", path);
}

static void words(const char** p, int count, const char* line) {
    int k;
    for (k = 0; k < count; k++) {
        long v = hex8(p);
        if (v < 0) die("too few 8-digit words", line);
        printf(" #x%08lX", v);
    }
}

/* the end of a seed's section: its steps' list closed (and an empty "next" list) when no "next 40" came */
static void end_seed(int next) {
    printf(next ? "))" : ") ())");
}

static void vrnd(const char* path) {
    char line[1024];
    int in_seed = 0, cases = 0, next = 0;
    FILE* f = fopen(path, "r");
    if (!f) die("cannot read", path);
    printf("(defparameter *vfpu-rnd-cases*\n  '(");
    while (fgets(line, sizeof line, f)) {
        const char* p = line;
        if (!strncmp(line, "-- ", 3)) {
            if (in_seed) end_seed(next);
            in_seed = 0;
            if (!strncmp(line, "-- seed ", 8)) {
                long s;
                p = line + 8;
                s = hex8(&p);
                if (s < 0) die("a seed that is not 8 hex digits", line);
                printf("%s(#x%08lX (", cases++ ? "\n    " : "", s);
                in_seed = 1, next = 0;
            }
            continue;
        }
        if (!in_seed) continue;
        if (!strncmp(line, "after vrnds RCX:", 16)) {
            p = line + 16;
            words(&p, 8, line);
            printf(")\n     (");
        } else if (!strncmp(line, "vrndi=", 6)) {
            p = line + 6;
            printf("(");
            words(&p, 1, line);
            if (strncmp(p, " RCX:", 5) != 0) die("no RCX after the value", line);
            p += 5;
            words(&p, 8, line);
            printf(")");
        } else if (!strncmp(line, "next 40:", 8)) {
            p = line + 8;
            printf(")\n     (");
            words(&p, 8, line);
            next = 8;
        } else if (next > 0 && next < 40) {
            words(&p, 8, line);
            next += 8;
        } else if (line[0] != '\n') {
            die("a line of no known shape in a seed's section", line);
        }
    }
    if (in_seed) end_seed(next);
    printf("))\n");
    fclose(f);
    if (cases == 0) die("no seed section", path);
}

int main(int argc, char** argv) {
    if (argc != 3) return fprintf(stderr, "usage: pspauto EXACT.EXPECTED VRND.EXPECTED > cases.lisp\n"), 2;
    printf("(in-package :isa.mips)\n");
    exact(argv[1]);
    vrnd(argv[2]);
    return 0;
}
