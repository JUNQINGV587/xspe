/* SPDX-License-Identifier: GPL-3.0-or-later */
/* sm53_witness: the places of the SM53 fields that ScarletNX's Sail does not read (tools/sailscaf/sm53.names, in
   src/isa/sm53/gen/enc.lisp) against two independent sources, both MIT and read as facts only: Mesa's GM107 emitter
   ([MESAGM107] nv50_ir_emit_gm107.cpp) and envytools' GM107 disassembler ([ENVYGM107] gm107.c). For each claim:

   - enc.lisp's encoding has the field at its bit and width;
   - Mesa's emitter function has each text (spaces ignored), for example "emitField(0x14,24," for a field of 24 bits
     at 20, or "emitInsn(0xe2900000,false)" for an opcode written with no guard;
   - envytools' table has a line of the mnemonic with each text, and with NOPRED, none with "T(pred)".

   This checks the field positions, not the semantics. Usage: witness ENC.lisp MESA.cpp ENVY.c (the test's cmake
   script passes the files of the checkouts that XSPE_MESA_DIR and XSPE_ENVYTOOLS_DIR name). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct claim {
    const char* enc;   /* the encoding in enc.lisp */
    const char* field; /* its field, or NULL for a claim about the guard only */
    int lo, width;
    const char* mesa_fn;   /* CodeEmitterGM107::<fn>(), or NULL where Mesa emits no such instruction */
    const char* mesa[3];   /* texts its body must hold */
    const char* envy;      /* the mnemonic of envytools' table */
    const char* envy_has;  /* a text of that line */
    int nopred;            /* 1: no guard (Mesa's emitInsn(..., false); no T(pred) in envytools) */
};

#define TARGET24 "emitField(0x14,24,"
#define ADDR32 "emitField(0x14,32,"
#define COND5 "emitCond5(0x00,CC_TR)"
#define CBUF5 "emitField(0x05,1,1)"
static const struct claim claims[] = {
    {"bra", "target", 20, 24, "emitBRA", {"emitInsn(0xe2400000)", TARGET24}, "bra", "BTARG", 0},
    {"bra", "cc-test", 0, 5, "emitBRA", {COND5}, "bra", "T(f0f8_0)", 0},
    {"bra", "cbuf-form", 5, 1, "emitBRA", {CBUF5}, "bra", "0xe240000000000020ull,0xfff0000000000020ull", 0},
    {"brx", "target", 20, 24, "emitBRA", {"emitInsn(0xe2500000)", TARGET24}, "brx", "S24_20", 0},
    {"brx", "cc-test", 0, 5, "emitBRA", {COND5}, "brx", "T(f0f8_0)", 0},
    {"brx", "cbuf-form", 5, 1, "emitBRA", {CBUF5}, "brx", "0xe250000000000020ull,0xfff0000000000020ull", 0},
    {"jmp", "addr", 20, 32, "emitBRA", {"emitInsn(0xe2100000)", ADDR32}, "jmp", "U32_20", 0},
    {"jmp", "cc-test", 0, 5, "emitBRA", {COND5}, "jmp", "T(f0f8_0)", 0},
    {"jmp", "cbuf-form", 5, 1, "emitBRA", {CBUF5}, "jmp", "0xe210000000000020ull,0xfff0000000000020ull", 0},
    {"jmx", "addr", 20, 32, "emitBRA", {"emitInsn(0xe2000000)", ADDR32}, "jmx", "S32_20", 0},
    {"jmx", "cc-test", 0, 5, "emitBRA", {COND5}, "jmx", "T(f0f8_0)", 0},
    {"jmx", "cbuf-form", 5, 1, "emitBRA", {CBUF5}, "jmx", "0xe200000000000020ull,0xfff0000000000020ull", 0},
    {"cal", "target", 20, 24, "emitCAL", {"emitInsn(0xe2600000,false)", TARGET24}, "cal", "BTARG", 1},
    {"cal", "cbuf-form", 5, 1, "emitCAL", {CBUF5}, "cal", "0xe260000000000020ull,0xfff0000000000020ull", 1},
    /* JCAL: Mesa writes no guard, envytools reads one (flow.lisp: guarded, a HYPOTHESIS) */
    {"jcal", "addr", 20, 32, "emitCAL", {"emitInsn(0xe2200000,false)", ADDR32}, "jcal", "U32_20", 0},
    {"jcal", "cbuf-form", 5, 1, "emitCAL", {CBUF5}, "jcal", "0xe220000000000020ull,0xfff0000000000020ull", 0},
    {"pret", "target", 20, 24, "emitPRET", {"emitInsn(0xe2700000,false)", TARGET24}, "pret", "BTARG", 1},
    {"pret", "cbuf-form", 5, 1, "emitPRET", {CBUF5}, "pret", "0xe270000000000020ull,0xfff0000000000020ull", 1},
    {"ssy", "target", 20, 24, "emitSSY", {"emitInsn(0xe2900000,false)", TARGET24}, "ssy", "BTARG", 1},
    {"ssy", "cbuf-form", 5, 1, "emitSSY", {CBUF5}, "ssy", "0xe290000000000020ull,0xfff0000000000020ull", 1},
    {"pbk", "target", 20, 24, "emitPBK", {"emitInsn(0xe2a00000,false)", TARGET24}, "pbk", "BTARG", 1},
    {"pbk", "cbuf-form", 5, 1, "emitPBK", {CBUF5}, "pbk", "0xe2a0000000000020ull,0xfff0000000000020ull", 1},
    {"pcnt", "target", 20, 24, "emitPCNT", {"emitInsn(0xe2b00000,false)", TARGET24}, "pcnt", "BTARG", 1},
    {"pcnt", "cbuf-form", 5, 1, "emitPCNT", {CBUF5}, "pcnt", "0xe2b0000000000020ull,0xfff0000000000020ull", 1},
    /* PEXIT: Mesa does not emit it; envytools only */
    {"pexit", "target", 20, 24, NULL, {NULL}, "pexit", "BTARG", 0},
    {"sync", "cc-test", 0, 5, "emitSYNC", {"emitInsn(0xf0f80000)", COND5}, "sync", "T(f0f8_0)", 0},
    {"brk", "cc-test", 0, 5, "emitBRK", {"emitInsn(0xe3400000)", COND5}, "brk", "T(f0f8_0)", 0},
    {"cont", "cc-test", 0, 5, "emitCONT", {"emitInsn(0xe3500000)", COND5}, "cont", "T(f0f8_0)", 0},
    {"ret", "cc-test", 0, 5, "emitRET", {"emitInsn(0xe3200000)", COND5}, "ret", "T(f0f8_0)", 0},
    {"exit", "cc-test", 0, 5, "emitEXIT", {"emitInsn(0xe3000000)", COND5}, "exit", "T(f0f8_0)", 0},
    {"kil", "cc-test", 0, 5, "emitKIL", {"emitInsn(0xe3300000)", COND5}, "kil", "T(f0f8_0)", 0},
};

static char* slurp(const char* path) {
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

/* S without spaces and tabs, in a new string */
static char* squeeze(const char* s, size_t n) {
    char* o = malloc(n + 1);
    size_t k = 0, i;
    for (i = 0; i < n; i++)
        if (s[i] != ' ' && s[i] != '\t') o[k++] = s[i];
    o[k] = 0;
    return o;
}

/* the bit and width of FIELD in ENC's pattern in enc.lisp; 0 when found */
static int enc_field(const char* lisp, const char* enc, const char* field, int* lo, int* width) {
    char key[64];
    const char *p, *q;
    int bit = 64;
    snprintf(key, sizeof key, "(defsm53enc %s \"", enc);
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

/* Mesa's body of CodeEmitterGM107::FN(), squeezed */
static char* mesa_body(const char* mesa, const char* fn) {
    char key[96];
    const char *p, *e;
    snprintf(key, sizeof key, "CodeEmitterGM107::%s()\n{", fn);
    p = strstr(mesa, key);
    if (!p) return NULL;
    e = strstr(p, "\n}\n");
    return e ? squeeze(p, (size_t)(e - p)) : NULL;
}

/* envytools' table line of MNEMONIC that holds HAS, squeezed; with NOPRED, every line of it must lack T(pred) */
static int envy_line(const char* envy, const char* mnemonic, const char* has, int nopred) {
    char name[32];
    const char* p = envy;
    int found = 0, pred = 0;
    snprintf(name, sizeof name, "\"%s\")", mnemonic);
    while ((p = strchr(p, '\n')) != NULL) {
        const char* e;
        char* line;
        p++;
        e = strchr(p, '\n');
        if (!e) break;
        line = squeeze(p, (size_t)(e - p));
        if (!strncmp(line, "{0x", 3) && strstr(line, name)) {
            if (strstr(line, has)) found = 1;
            if (strstr(line, "T(pred)")) pred = 1;
        }
        free(line);
    }
    return found && !(nopred && pred);
}

int main(int argc, char** argv) {
    char *lisp, *mesa, *envy;
    size_t i;
    int bad = 0;
    if (argc != 4) {
        fprintf(stderr, "usage: witness ENC.lisp MESA.cpp ENVY.c\n");
        return 2;
    }
    lisp = slurp(argv[1]);
    mesa = slurp(argv[2]);
    envy = slurp(argv[3]);
    for (i = 0; i < sizeof claims / sizeof claims[0]; i++) {
        const struct claim* c = &claims[i];
        int lo = -1, width = -1, ok_enc, ok_mesa = 1, ok_envy, k;
        ok_enc = !enc_field(lisp, c->enc, c->field, &lo, &width) && lo == c->lo && width == c->width;
        if (c->mesa_fn) {
            char* body = mesa_body(mesa, c->mesa_fn);
            ok_mesa = body != NULL;
            for (k = 0; ok_mesa && k < 3 && c->mesa[k]; k++) ok_mesa = strstr(body, c->mesa[k]) != NULL;
            free(body);
        }
        ok_envy = envy_line(envy, c->envy, c->envy_has, c->nopred);
        printf("%-6s %-10s %2d:%-2d enc %s, mesa %s, envytools %s%s\n", c->enc, c->field, c->lo, c->width,
               ok_enc ? "ok" : "WRONG", c->mesa_fn ? (ok_mesa ? "ok" : "WRONG") : "-", ok_envy ? "ok" : "WRONG",
               c->nopred ? " (no guard)" : "");
        bad += !ok_enc || !ok_mesa || !ok_envy;
    }
    if (bad) {
        printf("FAIL: %d claims\n", bad);
        return 1;
    }
    printf("PASS: %d fields, each as Mesa's GM107 emitter and envytools place it\n",
           (int)(sizeof claims / sizeof claims[0]));
    return 0;
}
