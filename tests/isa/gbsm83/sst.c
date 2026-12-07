/* SPDX-License-Identifier: GPL-3.0-or-later
 *
 * sst.c - SingleStepTests' GBSM83 tests ([SSTGBSM83], MIT) as Lisp cases, for tests/isa/gbsm83/sstdiff.lisp
 * (tests gbsm83_sst and lower_gbsm83_sst).
 *
 * Each JSON file of the set holds 1000 tests of one opcode (00.json, "cb 46.json"): the registers and the
 * bytes of memory before and after one instruction, and its M-cycles. This program samples N tests of
 * each file (every STRIDE-th from the first) and writes them as one array of numbers, per case: the
 * opcode (#x100 + its second byte after #xCB), the 12 registers before (pc sp a b c d e f h l ime ei: ei,
 * an EI not yet in effect, is 0 where a state has none; the "ie" of the states before is no CPU register
 * and is not read), the count of memory bytes and (address value) pairs; the
 * same after; the count of M-cycles and, for each, its kind (0 a read, 1 a write, 2 an internal cycle),
 * its address and its value (the set's "r-m", "-wm", "---").
 *
 * usage: sst DIR N STRIDE > cases.lisp
 */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- a small JSON reader: the values in one array of nodes ---- */
enum { J_NUM, J_STR, J_ARR, J_OBJ, J_TRUE, J_FALSE, J_NULL };
typedef struct { int kind; long num; const char* s; int len; int first, next; const char* key; int keylen; } Node;
static Node* g_n;
static int g_nn, g_cap;
static const char* g_p;

static void die(const char* what, const char* value) {
    fprintf(stderr, "sst: %s: %s\n", what, value);
    exit(1);
}

static int node(int kind) {
    if (g_nn == g_cap) {
        g_cap = g_cap ? g_cap * 2 : 4096;
        g_n = (Node*)realloc(g_n, (size_t)g_cap * sizeof *g_n);
        if (!g_n) exit(1);
    }
    memset(&g_n[g_nn], 0, sizeof *g_n);
    g_n[g_nn].kind = kind, g_n[g_nn].first = g_n[g_nn].next = -1;
    return g_nn++;
}

static void ws(void) {
    while (*g_p && isspace((unsigned char)*g_p)) ++g_p;
}

static void str(const char** s, int* len) {
    if (*g_p != '"') die("a string expected at", g_p);
    *s = ++g_p;
    while (*g_p && *g_p != '"') g_p += *g_p == '\\' ? 2 : 1;
    *len = (int)(g_p - *s);
    ++g_p;
}

static int value(void) {
    int n, last = -1;
    ws();
    if (*g_p == '{' || *g_p == '[') {
        int obj = *g_p == '{';
        n = node(obj ? J_OBJ : J_ARR);
        ++g_p;
        ws();
        while (*g_p && *g_p != (obj ? '}' : ']')) {
            const char* k = NULL;
            int kl = 0, c;
            if (obj) {
                str(&k, &kl);
                ws();
                if (*g_p++ != ':') die("a colon expected at", g_p - 1);
            }
            c = value();
            g_n[c].key = k, g_n[c].keylen = kl;
            if (last < 0) g_n[n].first = c;
            else g_n[last].next = c;
            last = c;
            ws();
            if (*g_p == ',') ++g_p, ws();
        }
        ++g_p;
        return n;
    }
    if (*g_p == '"') {
        n = node(J_STR);
        str(&g_n[n].s, &g_n[n].len);
        return n;
    }
    if (!strncmp(g_p, "true", 4)) return g_p += 4, node(J_TRUE);
    if (!strncmp(g_p, "false", 5)) return g_p += 5, node(J_FALSE);
    if (!strncmp(g_p, "null", 4)) return g_p += 4, node(J_NULL);
    n = node(J_NUM);
    g_n[n].num = strtol(g_p, (char**)&g_p, 10);
    return n;
}

static int get(int obj, const char* key) {
    int c;
    for (c = g_n[obj].first; c >= 0; c = g_n[c].next)
        if ((int)strlen(key) == g_n[c].keylen && !strncmp(g_n[c].key, key, (size_t)g_n[c].keylen)) return c;
    return -1;
}


static long num(int obj, const char* key) {
    int c = get(obj, key);
    return c < 0 ? 0 : g_n[c].num;
}

static int g_words;
static void put(long v) {
    printf("%s%ld", g_words % 16 ? " " : "\n   ", v);
    ++g_words;
}

static void state(int s) {
    static const char* regs[] = {"pc", "sp", "a", "b", "c", "d", "e", "f", "h", "l", "ime"};
    int i, ram = get(s, "ram"), c, n = 0;
    for (i = 0; i < 11; ++i) put(num(s, regs[i]));
    put(num(s, "ei"));
    for (c = ram >= 0 ? g_n[ram].first : -1; c >= 0; c = g_n[c].next) ++n;
    put(n);
    for (c = ram >= 0 ? g_n[ram].first : -1; c >= 0; c = g_n[c].next) {
        int a = g_n[c].first;
        put(g_n[a].num);
        put(g_n[g_n[a].next].num);
    }
}

int main(int argc, char** argv) {
    int n, stride, t, cases = 0;
    if (argc != 4) return fprintf(stderr, "usage: sst DIR N STRIDE > cases.lisp\n"), 2;
    n = atoi(argv[2]), stride = atoi(argv[3]);
    printf("(in-package :isa.gbsm83)\n(defparameter *sst-cases*\n  (coerce '(");
    for (t = 0; t < 512; ++t) {
        char path[4096];
        FILE* f;
        long size;
        char* text;
        int root, c, k = 0, taken = 0;
        if (t < 256) snprintf(path, sizeof path, "%s/%02x.json", argv[1], t);
        else snprintf(path, sizeof path, "%s/cb %02x.json", argv[1], t - 256);
        f = fopen(path, "rb");
        if (!f) continue; /* the illegal opcodes and the prefix have no file */
        fseek(f, 0, SEEK_END);
        size = ftell(f);
        fseek(f, 0, SEEK_SET);
        text = (char*)malloc((size_t)size + 1);
        if (!text || fread(text, 1, (size_t)size, f) != (size_t)size) die("cannot read", path);
        text[size] = 0;
        fclose(f);
        g_nn = 0, g_p = text;
        root = value();
        for (c = g_n[root].first; c >= 0 && taken < n; c = g_n[c].next, ++k) {
            int cy = get(c, "cycles"), m = 0, q;
            if (k % stride) continue;
            put(t);
            state(get(c, "initial"));
            state(get(c, "final"));
            for (q = cy >= 0 ? g_n[cy].first : -1; q >= 0; q = g_n[q].next) ++m;
            put(m);
            for (q = cy >= 0 ? g_n[cy].first : -1; q >= 0; q = g_n[q].next) {
                int a = g_n[q].first, v = g_n[a].next, kd = g_n[v].next;
                const char* ks = g_n[kd].s;
                put(!strncmp(ks, "r-m", 3) ? 0 : !strncmp(ks, "-wm", 3) ? 1 : !strncmp(ks, "---", 3) ? 2 : (die("a cycle kind", ks), 0));
                put(g_n[a].kind == J_NUM ? g_n[a].num : 0);
                put(g_n[v].kind == J_NUM ? g_n[v].num : 0);
            }
            ++taken, ++cases;
        }
        free(text);
    }
    printf(")\n   '(simple-array (unsigned-byte 32) (*))))\n");
    printf("(declaim (type (simple-array (unsigned-byte 32) (%d)) *sst-cases*))\n", g_words);
    printf("(defconstant +sst-count+ %d)\n", cases);
    return 0;
}
