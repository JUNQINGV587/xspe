/* SPDX-License-Identifier: GPL-3.0-or-later */
/* gbsm83gen: the GBSM83's opcode table from gbdev's gb-opcodes (Opcodes.json, CC0-1.0).
     gbsm83gen --json OPCODES.JSON --sha256 HEX --version TEXT -o OPCODES.LISP
   Facts only (the table's licence is not one CLAUDE.md lists for code): each opcode's mnemonic, its
   operands as the table describes them, its length in bytes, its cycles (two counts for a conditional
   one: taken, not taken) and what it does to each flag (Z N H C: the flag computed, 0, 1 or - kept).
   OPCODES.LISP receives one line each, the 256 unprefixed opcodes then the 256 after #xCB:
     (defgbsm83op #x22 ld ((hl :mem :inc) (a)) :bytes 1 :cycles (8) :flags "----")
     (defgbsm83cb #x7C bit ((7) (h)) :bytes 2 :cycles (8) :flags "Z01-")
   An operand is (name [:bytes n] [:mem] [:inc] [:dec]): a register or condition (a b c d e h l af bc de
   hl sp nz z nc), an immediate (n8 n16 a8 a16 e8, :bytes long), a number (a bit index, an RST vector),
   :mem when the table says it is not immediate (the memory at it). A key, a value or an entry this
   reader does not understand stops it, naming the opcode. */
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
    fprintf(stderr, "gbsm83gen: %s: %s\n", what, value);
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

static void lower_into(char* d, size_t cap, const char* s, int len) {
    int i;
    for (i = 0; i < len && (size_t)i + 1 < cap; ++i) d[i] = (char)tolower((unsigned char)s[i]);
    d[i] = 0;
}

/* one table entry: OP its key's number */
static void entry(FILE* o, const char* form, int e, const char* key) {
    int m = get(e, "mnemonic"), b = get(e, "bytes"), cy = get(e, "cycles"), ops = get(e, "operands");
    int fl = get(e, "flags"), c, k, op = (int)strtol(key, NULL, 16);
    char mn[32], fs[5] = "";
    static const char* flag_keys[] = {"Z", "N", "H", "C"};
    if (m < 0 || b < 0 || cy < 0 || ops < 0 || fl < 0) die("an entry without mnemonic, bytes, cycles, operands and flags", key);
    for (c = g_n[e].first; c >= 0; c = g_n[c].next) {
        char kk[32];
        lower_into(kk, sizeof kk, g_n[c].key, g_n[c].keylen);
        if (strcmp(kk, "mnemonic") && strcmp(kk, "bytes") && strcmp(kk, "cycles") && strcmp(kk, "operands") &&
            strcmp(kk, "immediate") && strcmp(kk, "flags"))
            die("an entry key this reader does not know", kk);
    }
    lower_into(mn, sizeof mn, g_n[m].s, g_n[m].len);
    fprintf(o, "(%s #x%02X %s (", form, op, mn);
    for (c = g_n[ops].first, k = 0; c >= 0; c = g_n[c].next, ++k) {
        int nm = get(c, "name"), im = get(c, "immediate"), by = get(c, "bytes"), inc = get(c, "increment"),
            dec = get(c, "decrement"), q;
        char name[16];
        if (nm < 0 || im < 0) die("an operand without name and immediate", key);
        for (q = g_n[c].first; q >= 0; q = g_n[q].next) {
            char kk[16];
            lower_into(kk, sizeof kk, g_n[q].key, g_n[q].keylen);
            if (strcmp(kk, "name") && strcmp(kk, "immediate") && strcmp(kk, "bytes") && strcmp(kk, "increment") &&
                strcmp(kk, "decrement"))
                die("an operand key this reader does not know", kk);
        }
        lower_into(name, sizeof name, g_n[nm].s, g_n[nm].len);
        fprintf(o, "%s(", k ? " " : "");
        if (name[0] == '$') fprintf(o, "#x%02lX", strtol(name + 1, NULL, 16));
        else if (isdigit((unsigned char)name[0])) fprintf(o, "%s", name);
        else fprintf(o, "%s", name);
        if (by >= 0) fprintf(o, " :bytes %ld", g_n[by].num);
        if (g_n[im].kind == J_FALSE) fprintf(o, " :mem");
        if (inc >= 0 && g_n[inc].kind == J_TRUE) fprintf(o, " :inc");
        if (dec >= 0 && g_n[dec].kind == J_TRUE) fprintf(o, " :dec");
        fprintf(o, ")");
    }
    fprintf(o, ") :bytes %ld :cycles (", g_n[b].num);
    for (c = g_n[cy].first, k = 0; c >= 0; c = g_n[c].next, ++k) fprintf(o, "%s%ld", k ? " " : "", g_n[c].num);
    for (k = 0; k < 4; ++k) {
        int f = get(fl, flag_keys[k]);
        if (f < 0 || g_n[f].kind != J_STR || g_n[f].len != 1) die("a flag that is not one letter", key);
        fs[k] = g_n[f].s[0];
        if (!strchr("ZNHC01-", fs[k])) die("a flag letter this reader does not know", key);
    }
    fprintf(o, ") :flags \"%s\")\n", fs);
}

int main(int argc, char** argv) {
    const char *json = NULL, *sha = NULL, *version = NULL, *out = NULL;
    FILE *in, *o;
    long size;
    char* text;
    int i, root, t;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--json") && i + 1 < argc) json = argv[++i];
        else if (!strcmp(argv[i], "--sha256") && i + 1 < argc) sha = argv[++i];
        else if (!strcmp(argv[i], "--version") && i + 1 < argc) version = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc) out = argv[++i];
        else die("an argument it does not take", argv[i]);
    }
    if (!json || !sha || !version || !out) {
        fprintf(stderr, "usage: gbsm83gen --json OPCODES.JSON --sha256 HEX --version TEXT -o OPCODES.LISP\n");
        return 2;
    }
    in = fopen(json, "rb");
    if (!in) return perror(json), 1;
    fseek(in, 0, SEEK_END);
    size = ftell(in);
    fseek(in, 0, SEEK_SET);
    text = (char*)malloc((size_t)size + 1);
    if (!text || fread(text, 1, (size_t)size, in) != (size_t)size) die("cannot read", json);
    text[size] = 0;
    fclose(in);
    g_p = text;
    root = value();
    o = fopen(out, "w");
    if (!o) return perror(out), 1;
    fprintf(o, ";;;; opcodes.lisp - the GBSM83's opcode table (generated, do not edit).\n");
    fprintf(o, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(o, ";;;; GENERATED by tools/gbsm83gen (gbsm83gen) from gbdev's gb-opcodes, Opcodes.json [GBOPCODES],\n");
    fprintf(o, ";;;; %s, whose SHA-256 is\n;;;; %s.\n", version, sha);
    fprintf(o, ";;;; Facts only: each opcode's mnemonic, operands, bytes, cycles and flags (Z N H C: the flag\n");
    fprintf(o, ";;;; computed, 0, 1, - kept); the semantics are written by hand (src/isa/gbsm83).\n");
    fprintf(o, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target gbsm83-regen.\n\n(in-package :isa.gbsm83)\n\n");
    for (t = 0; t < 2; ++t) {
        int tab = get(root, t ? "cbprefixed" : "unprefixed"), c;
        if (tab < 0) die("no table", t ? "cbprefixed" : "unprefixed");
        for (i = 0; i < 256; ++i) {
            char key[8];
            snprintf(key, sizeof key, "0x%02X", i);
            c = get(tab, key);
            if (c < 0) die("no entry", key);
            entry(o, t ? "defgbsm83cb" : "defgbsm83op", c, key);
        }
        fprintf(o, "\n");
    }
    fclose(o);
    fprintf(stderr, "gbsm83gen: 256 opcodes, 256 after #xCB\n");
    return 0;
}
