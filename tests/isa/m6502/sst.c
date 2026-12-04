/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * sst.c - Tom Harte's SingleStepTests for the 6502 family ([SST65X02],
 * [SST65816], MIT) as Lisp cases, for tests/isa/m6502/sstdiff.lisp (tests
 * m6502_sst_<set>).
 *
 * Each JSON file of a set holds the tests of one opcode: the processor's
 * state and the bytes of memory before and after one instruction, and the
 * bus cycles it made, [address, value, kind]. This program samples N tests
 * of each file (every STRIDE-th from the first) and writes them as one
 * array of numbers:
 *
 *   per case: the R registers before (in the order REGS names them), the
 *             count of memory bytes and (address value) pairs; the same
 *             after; the count of cycles and (address value kind) triples,
 *             kind 0 a read, 1 a write, 2 an internal cycle (the 65C816
 *             sets' cycles with no access: their value is null and their
 *             kind has neither "r" nor "w"), the value 256 when null.
 *
 * Output: (defparameter *sst-set* "NAME") (defconstant +sst-regs+ R)
 * (defconstant +sst-words+ n) and *sst-cases*, a (simple-array (unsigned-byte
 * 32) (n)) in package ISA.M6502.
 *
 * usage: sst DIR SUFFIX REGS N STRIDE NAME > cases.lisp
 *   DIR     the set's folder (<checkout>/6502/v1)
 *   SUFFIX  what follows the opcode in a file's name (".json", ".e.json")
 *   REGS    the registers, comma separated (pc,s,a,x,y,p)
 *   OPCODES (optional, after NAME) a list of opcodes to take, comma
 *           separated hex; all 256 without it
 */

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- a small JSON reader: values in one array of nodes ---- */

enum { J_NUM, J_STR, J_ARR, J_OBJ, J_NULL };

typedef struct {
    int kind;
    long num;
    const char *str; /* J_STR: into the text, not terminated; len */
    int len;
    int first, next; /* children: first child, next sibling (-1 none) */
    int key;         /* in an object: the key's node */
} jnode;

static jnode *nodes;
static int nnodes, cap;
static const char *src;
static size_t pos, srclen;

static int newnode(int kind) {
    if (nnodes == cap) {
        cap = cap ? cap * 2 : 1 << 16;
        nodes = realloc(nodes, (size_t)cap * sizeof *nodes);
        if (!nodes) {
            perror("sst");
            exit(1);
        }
    }
    memset(&nodes[nnodes], 0, sizeof *nodes);
    nodes[nnodes].kind = kind;
    nodes[nnodes].first = nodes[nnodes].next = nodes[nnodes].key = -1;
    return nnodes++;
}

static void ws(void) {
    while (pos < srclen && isspace((unsigned char)src[pos]))
        pos++;
}

static void fail(const char *what) {
    fprintf(stderr, "sst: bad JSON at %zu: %s\n", pos, what);
    exit(1);
}

static int value(void);

static int string(void) {
    int n = newnode(J_STR);
    if (src[pos] != '"')
        fail("a string");
    pos++;
    nodes[n].str = src + pos;
    while (pos < srclen && src[pos] != '"') {
        if (src[pos] == '\\')
            pos++;
        pos++;
    }
    nodes[n].len = (int)(src + pos - nodes[n].str);
    pos++;
    return n;
}

static int value(void) {
    ws();
    if (pos >= srclen)
        fail("end of text");
    char c = src[pos];
    if (c == '"')
        return string();
    if (c == '[' || c == '{') {
        int n = newnode(c == '[' ? J_ARR : J_OBJ), last = -1;
        pos++;
        ws();
        if (src[pos] == (c == '[' ? ']' : '}')) {
            pos++;
            return n;
        }
        for (;;) {
            int key = -1;
            if (c == '{') {
                ws();
                key = string();
                ws();
                if (src[pos++] != ':')
                    fail("a colon");
            }
            int v = value();
            nodes[v].key = key;
            if (last < 0)
                nodes[n].first = v;
            else
                nodes[last].next = v;
            last = v;
            ws();
            if (src[pos] == ',') {
                pos++;
                continue;
            }
            if (src[pos] == (c == '[' ? ']' : '}')) {
                pos++;
                return n;
            }
            fail("a comma or an end");
        }
    }
    if (c == 'n') {
        pos += 4;
        return newnode(J_NULL);
    }
    if (c == '-' || isdigit((unsigned char)c)) {
        int n = newnode(J_NUM);
        char *end;
        nodes[n].num = strtol(src + pos, &end, 10);
        pos = (size_t)(end - src);
        return n;
    }
    if (c == 't' || c == 'f') { /* booleans: not in these sets */
        fail("a boolean");
    }
    fail("a value");
    return -1;
}

static int member(int obj, const char *key) {
    for (int c = nodes[obj].first; c >= 0; c = nodes[c].next) {
        int k = nodes[c].key;
        if ((int)strlen(key) == nodes[k].len && !memcmp(nodes[k].str, key, (size_t)nodes[k].len))
            return c;
    }
    return -1;
}

static int count(int arr) {
    int n = 0;
    for (int c = nodes[arr].first; c >= 0; c = nodes[c].next)
        n++;
    return n;
}

static int nth(int arr, int i) {
    int c = nodes[arr].first;
    while (i-- > 0 && c >= 0)
        c = nodes[c].next;
    return c;
}

/* ---- output ---- */

static long words;
static int column;

static void out(long v) {
    printf("%s%ld", column == 0 ? "\n  " : " ", v);
    column = (column + 1) % 16;
    words++;
}

static char *regs[16];
static int nregs;

static void state(int st) {
    for (int r = 0; r < nregs; r++) {
        int v = member(st, regs[r]);
        if (v < 0) {
            fprintf(stderr, "sst: no register %s\n", regs[r]);
            exit(1);
        }
        out(nodes[v].num);
    }
    int ram = member(st, "ram");
    out(count(ram));
    for (int c = nodes[ram].first; c >= 0; c = nodes[c].next) {
        out(nodes[nth(c, 0)].num);
        out(nodes[nth(c, 1)].num);
    }
}

static void cycles(int cy) {
    out(count(cy));
    for (int c = nodes[cy].first; c >= 0; c = nodes[c].next) {
        int a = nth(c, 0), v = nth(c, 1), k = nth(c, 2);
        out(nodes[a].kind == J_NUM ? nodes[a].num : 0);
        out(nodes[v].kind == J_NUM ? nodes[v].num : 256);
        int kind = 2;
        if (nodes[k].kind == J_STR) {
            const char *s = nodes[k].str;
            int len = nodes[k].len;
            if (len == 4 && !memcmp(s, "read", 4))
                kind = 0;
            else if (len == 5 && !memcmp(s, "write", 5))
                kind = 1;
            else if (memchr(s, 'r', (size_t)len))
                kind = 0;
            else if (memchr(s, 'w', (size_t)len))
                kind = 1;
        }
        out(kind);
    }
}

static char *slurp(const char *path, size_t *len) {
    FILE *f = fopen(path, "rb");
    if (!f) {
        perror(path);
        exit(1);
    }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *b = malloc((size_t)n + 1);
    if (!b || fread(b, 1, (size_t)n, f) != (size_t)n) {
        perror(path);
        exit(1);
    }
    fclose(f);
    b[n] = 0;
    *len = (size_t)n;
    return b;
}

int main(int argc, char **argv) {
    if (argc < 7) {
        fprintf(stderr, "usage: sst DIR SUFFIX REGS N STRIDE NAME [OPCODES]\n");
        return 2;
    }
    const char *dir = argv[1], *suffix = argv[2];
    char *r = strtok(argv[3], ",");
    while (r && nregs < 16) {
        regs[nregs++] = r;
        r = strtok(NULL, ",");
    }
    int n = atoi(argv[4]), stride = atoi(argv[5]);
    int take[256];
    for (int i = 0; i < 256; i++)
        take[i] = argc < 8;
    if (argc >= 8) {
        char *o = strtok(argv[7], ",");
        while (o) {
            take[strtol(o, NULL, 16) & 255] = 1;
            o = strtok(NULL, ",");
        }
    }
    printf(";;;; the SingleStepTests set %s, sampled (tests/isa/m6502/sst.c). GENERATED.\n", argv[6]);
    printf("(in-package :isa.m6502)\n(defparameter *sst-set* \"%s\")\n(defconstant +sst-regs+ %d)\n",
           argv[6], nregs);
    printf("(defparameter *sst-cases*\n (coerce '(");
    for (int op = 0; op < 256; op++) {
        if (!take[op])
            continue;
        char path[4096];
        snprintf(path, sizeof path, "%s/%02x%s", dir, op, suffix);
        size_t len;
        char *text = slurp(path, &len);
        /* an empty file: no cases of the opcode (wdc65c02's WAI and STP) */
        size_t k = 0;
        while (k < len && isspace((unsigned char)text[k]))
            k++;
        if (k == len) {
            fprintf(stderr, "sst: %s has no cases\n", path);
            free(text);
            continue;
        }
        src = text;
        srclen = len;
        pos = 0;
        nnodes = 0;
        int all = value();
        int total = count(all);
        for (int i = 0; i < n && i * stride < total; i++) {
            int t = nth(all, i * stride);
            state(member(t, "initial"));
            state(member(t, "final"));
            cycles(member(t, "cycles"));
        }
        free(text);
    }
    printf(")\n  '(simple-array (unsigned-byte 32) (%ld))))\n", words);
    printf("(declaim (type (simple-array (unsigned-byte 32) (%ld)) *sst-cases*))\n", words);
    printf("(defconstant +sst-words+ %ld)\n", words);
    return 0;
}
