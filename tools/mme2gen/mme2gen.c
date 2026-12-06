/* SPDX-License-Identifier: GPL-3.0-or-later */
/* mme2gen: the encoding of the Turing macro unit (the MME of the 3D engine of Turing, Ampere and Ada) for xspe,
   from Mesa's description of it ([MESAMME] in docs/refs.md, MIT): src/nouveau/mme/mme_tu104.h and mme_tu104.c.
   It reads them and writes one Lisp file of forms, which is committed (src/isa/mme2/gen/enc.lisp;
   src/isa/mme2/defmme2.lisp reads them):

     (defmme2enc "FIELD:WIDTH ...")           the fields of an instruction, bit 95 first, as DEFINSN takes them
     (defmme2words B0 B1 B2)                  the word of memory that holds bits 0-31, 32-63 and 64-95
     (defmme2enum KIND (NAME CODE) ...)       the codes of one of Mesa's enumerations
     (defconstant +mme2-dram-words+ N)        the words of the unit's data RAM (MME_TU104_DRAM_COUNT)

   The fields come from mme_tu104_encode's lines

     pack_uint(b, LO, HI, insts[i].FIELD);    bits LO to HI of the 96-bit instruction b[0..2]

   whose FIELD is end_next, pred_mode, pred, imm[N], alu[N].op, alu[N].dst, alu[N].src[M], out[N].mthd or
   out[N].emit: Lisp's names end-next, pred-mode, pred, immN, aluN-op, aluN-dst, aluN-srcM, outN-mthd, outN-emit.
   The fields must cover the 96 bits once each. The order of the words comes from its lines

     out[i * 3 + W] = b[J];                   b[J] is the instruction's word W in memory

   The enumerations are mme_tu104_pred, mme_tu104_reg, mme_tu104_alu_op and mme_tu104_out_op of mme_tu104.h:
   KIND pred, reg, alu-op and out-op, each enumerator MME_TU104_<PREFIX>_<NAME> [= N] with Lisp's name (lower
   case, '_' as '-'). A code that no field of its kind can hold is Mesa's own, not the hardware's (the builder's
   MME_TU104_REG_VIRTUAL0, 32, past the 5 bits of a register field): it is left out, and a comment names it.

   Usage: mme2gen --root MESA --version V -o OUT.lisp */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_FIELDS 32
#define MAX_ENUM 64

static void die(const char* fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    fprintf(stderr, "mme2gen: ");
    vfprintf(stderr, fmt, ap);
    fprintf(stderr, "\n");
    va_end(ap);
    exit(1);
}

static char* slurp(const char* root, const char* rel) {
    char path[4096];
    FILE* f;
    long n;
    char* s;
    snprintf(path, sizeof path, "%s/%s", root, rel);
    f = fopen(path, "rb");
    if (!f) die("cannot read %s", path);
    if (fseek(f, 0, SEEK_END) != 0) die("cannot seek %s", path);
    n = ftell(f);
    if (n < 0 || fseek(f, 0, SEEK_SET) != 0) die("cannot seek %s", path);
    s = malloc((size_t)n + 1);
    if (!s) die("out of memory");
    if (fread(s, 1, (size_t)n, f) != (size_t)n) die("cannot read %s", path);
    s[n] = 0;
    fclose(f);
    return s;
}

/* the body of function NAME in C source S: from its "NAME(" at the start of a line to the "}" that starts a line */
static char* function_body(const char* s, const char* name) {
    char pat[128];
    const char* p = s;
    const char* end;
    char* b;
    snprintf(pat, sizeof pat, "\n%s(", name);
    p = strstr(s, pat);
    if (!p) die("mme_tu104.c has no function %s", name);
    end = strstr(p, "\n}");
    if (!end) die("%s has no end", name);
    b = malloc((size_t)(end - p) + 1);
    if (!b) die("out of memory");
    memcpy(b, p, (size_t)(end - p));
    b[end - p] = 0;
    return b;
}

struct field {
    char name[32];
    int lo, hi;
    const char* kind; /* the enumeration its codes come from, or NULL */
};

/* Mesa's member expression -> Lisp's field name and the enumeration of its codes */
static void field_name(const char* expr, struct field* f) {
    int n, m;
    char rest[32];
    f->kind = NULL;
    if (!strcmp(expr, "end_next"))
        strcpy(f->name, "end-next");
    else if (!strcmp(expr, "pred_mode"))
        strcpy(f->name, "pred-mode"), f->kind = "pred";
    else if (!strcmp(expr, "pred"))
        strcpy(f->name, "pred"), f->kind = "reg";
    else if (sscanf(expr, "imm[%d]%31s", &n, rest) == 1)
        snprintf(f->name, sizeof f->name, "imm%d", n);
    else if (sscanf(expr, "alu[%d].src[%d]%31s", &n, &m, rest) == 2)
        snprintf(f->name, sizeof f->name, "alu%d-src%d", n, m), f->kind = "reg";
    else if (sscanf(expr, "alu[%d].%31s", &n, rest) == 2 && !strcmp(rest, "op"))
        snprintf(f->name, sizeof f->name, "alu%d-op", n), f->kind = "alu-op";
    else if (sscanf(expr, "alu[%d].%31s", &n, rest) == 2 && !strcmp(rest, "dst"))
        snprintf(f->name, sizeof f->name, "alu%d-dst", n), f->kind = "reg";
    else if (sscanf(expr, "out[%d].%31s", &n, rest) == 2 && (!strcmp(rest, "mthd") || !strcmp(rest, "emit")))
        snprintf(f->name, sizeof f->name, "out%d-%s", n, rest), f->kind = "out-op";
    else
        die("mme_tu104_encode packs %s, a member this generator does not know", expr);
}

static int nfields;
static struct field fields[MAX_FIELDS];

static void read_fields(const char* body) {
    const char* p = body;
    while ((p = strstr(p, "pack_uint(b,")) != NULL) {
        int lo, hi;
        char expr[64];
        if (sscanf(p, "pack_uint(b, %d, %d, insts[i].%63[^)]);", &lo, &hi, expr) != 3)
            die("a pack_uint line not in the form pack_uint(b, LO, HI, insts[i].FIELD): %.60s", p);
        if (nfields == MAX_FIELDS) die("more than %d fields", MAX_FIELDS);
        if (lo < 0 || hi < lo || hi > 95) die("the field %s at %d:%d is not in the 96 bits", expr, lo, hi);
        field_name(expr, &fields[nfields]);
        fields[nfields].lo = lo;
        fields[nfields].hi = hi;
        nfields++;
        p++;
    }
    if (!nfields) die("mme_tu104_encode packs no field");
}

static int words[3] = {-1, -1, -1};

static void read_words(const char* body) {
    const char* p = body;
    int n = 0;
    while ((p = strstr(p, "out[i * 3 + ")) != NULL) {
        int w, j;
        if (sscanf(p, "out[i * 3 + %d] = b[%d];", &w, &j) != 2 || w < 0 || w > 2 || j < 0 || j > 2)
            die("a store of a word not in the form out[i * 3 + W] = b[J]: %.40s", p);
        if (words[j] >= 0) die("b[%d] is stored twice", j);
        words[j] = w;
        n++;
        p++;
    }
    if (n != 3) die("mme_tu104_encode stores %d words, not 3", n);
}

struct enumerator {
    char name[48];
    long code;
};

/* enumeration mme_tu104_<cname> of the header H, each MME_TU104_<prefix><NAME> */
static int read_enum(const char* h, const char* cname, const char* prefix, struct enumerator* out) {
    char pat[96];
    const char* p;
    const char* end;
    long next = 0;
    int n = 0;
    size_t plen = strlen(prefix);
    snprintf(pat, sizeof pat, "enum ENUM_PACKED mme_tu104_%s {", cname);
    p = strstr(h, pat);
    if (!p) die("mme_tu104.h has no %s", pat);
    p += strlen(pat);
    end = strstr(p, "};");
    if (!end) die("enum mme_tu104_%s has no end", cname);
    while (p < end) {
        char name[64];
        long v;
        int len = 0;
        while (p < end && isspace((unsigned char)*p)) p++;
        if (p >= end) break;
        if (strncmp(p, prefix, plen)) die("enum mme_tu104_%s: %.30s does not start with %s", cname, p, prefix);
        p += plen;
        while (p < end && (isalnum((unsigned char)*p) || *p == '_') && len < 63) name[len++] = *p++;
        name[len] = 0;
        while (p < end && *p == ' ') p++;
        if (*p == '=') {
            char* e;
            v = strtol(p + 1, &e, 0);
            if (e == p + 1) die("enum mme_tu104_%s: %s has no number", cname, name);
            p = e;
        } else {
            v = next;
        }
        while (p < end && *p == ' ') p++;
        if (*p != ',') die("enum mme_tu104_%s: no comma after %s", cname, name);
        p++;
        if (n == MAX_ENUM) die("enum mme_tu104_%s has more than %d enumerators", cname, MAX_ENUM);
        for (int i = 0; name[i]; i++) name[i] = name[i] == '_' ? '-' : (char)tolower((unsigned char)name[i]);
        snprintf(out[n].name, sizeof out[n].name, "%s", name);
        out[n].code = v;
        next = v + 1;
        n++;
    }
    return n;
}

int main(int argc, char** argv) {
    const char *root = NULL, *version = NULL, *outp = NULL;
    static const struct {
        const char *kind, *cname, *prefix;
    } enums[] = {{"pred", "pred", "MME_TU104_PRED_"},
                 {"reg", "reg", "MME_TU104_REG_"},
                 {"alu-op", "alu_op", "MME_TU104_ALU_OP_"},
                 {"out-op", "out_op", "MME_TU104_OUT_OP_"}};
    char *h, *c, *enc;
    char covered[96];
    FILE* f;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--root") && i + 1 < argc)
            root = argv[++i];
        else if (!strcmp(argv[i], "--version") && i + 1 < argc)
            version = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc)
            outp = argv[++i];
        else
            die("usage: mme2gen --root MESA --version V -o OUT.lisp");
    }
    if (!root || !version || !outp) die("usage: mme2gen --root MESA --version V -o OUT.lisp");
    h = slurp(root, "src/nouveau/mme/mme_tu104.h");
    c = slurp(root, "src/nouveau/mme/mme_tu104.c");
    enc = function_body(c, "mme_tu104_encode");
    read_fields(enc);
    read_words(enc);
    memset(covered, 0, sizeof covered);
    for (int i = 0; i < nfields; i++)
        for (int b = fields[i].lo; b <= fields[i].hi; b++) {
            if (covered[b]) die("bit %d is in two fields", b);
            covered[b] = 1;
        }
    for (int b = 0; b < 96; b++)
        if (!covered[b]) die("bit %d is in no field", b);

    f = fopen(outp, "w");
    if (!f) die("cannot write %s", outp);
    fprintf(f, ";;;; enc.lisp - the Turing macro unit's encoding (generated by tools/mme2gen, do not edit).\n");
    fprintf(f, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(f, ";;;; From Mesa's src/nouveau/mme/mme_tu104.h and mme_tu104.c ([MESAMME], MIT, Copyright 2022 Collabora\n");
    fprintf(f, ";;;; Ltd.) at %s:\n", version);
    fprintf(f, ";;;; the fields that mme_tu104_encode packs, the order of the three words in memory, and the codes of\n");
    fprintf(f, ";;;; its enumerations.\n\n(in-package :isa.mme2)\n\n");
    /* the fields, bit 95 first */
    fprintf(f, "(defmme2enc \"");
    for (int b = 95, first = 1; b >= 0;) {
        int i;
        for (i = 0; i < nfields && fields[i].hi != b; i++) {
        }
        if (i == nfields) die("no field ends at bit %d", b);
        fprintf(f, "%s%s:%d", first ? "" : " ", fields[i].name, fields[i].hi - fields[i].lo + 1);
        first = 0;
        b = fields[i].lo - 1;
    }
    fprintf(f, "\")\n");
    fprintf(f, ";; bits 0-31, 32-63 and 64-95 are these words of the instruction in memory\n");
    fprintf(f, "(defmme2words %d %d %d)\n", words[0], words[1], words[2]);
    for (size_t k = 0; k < sizeof enums / sizeof enums[0]; k++) {
        struct enumerator e[MAX_ENUM];
        int n = read_enum(h, enums[k].cname, enums[k].prefix, e), width = 0, col;
        for (int i = 0; i < nfields; i++)
            if (fields[i].kind && !strcmp(fields[i].kind, enums[k].kind) && fields[i].hi - fields[i].lo + 1 > width)
                width = fields[i].hi - fields[i].lo + 1;
        if (!width) die("no field holds a code of %s", enums[k].kind);
        for (int i = 0; i < n; i++)
            if (e[i].code >= (1L << width))
                fprintf(f, ";; %s's %s (%ld) is left out: no field of %d bits holds it\n", enums[k].kind,
                        e[i].name, e[i].code, width);
        fprintf(f, "(defmme2enum %s", enums[k].kind);
        col = 13 + (int)strlen(enums[k].kind);
        for (int i = 0; i < n; i++) {
            char item[80];
            int len;
            if (e[i].code >= (1L << width)) continue;
            len = snprintf(item, sizeof item, " (%s %ld)", e[i].name, e[i].code);
            if (col + len > 118) {
                fprintf(f, "\n ");
                col = 1;
            }
            fputs(item, f);
            col += len;
        }
        fprintf(f, ")\n");
    }
    {
        const char* d = strstr(h, "#define MME_TU104_DRAM_COUNT ");
        long n;
        char* e;
        if (!d) die("mme_tu104.h has no MME_TU104_DRAM_COUNT");
        d += strlen("#define MME_TU104_DRAM_COUNT ");
        n = strtol(d, &e, 0);
        if (e == d || n <= 0) die("MME_TU104_DRAM_COUNT is not a number");
        fprintf(f, ";; the words of the data RAM that DREAD and DWRITE reach (MME_TU104_DRAM_COUNT)\n");
        fprintf(f, "(defconstant +mme2-dram-words+ #x%lX)\n", n);
    }
    if (fclose(f) != 0) die("cannot write %s", outp);
    free(enc);
    free(c);
    free(h);
    return 0;
}
