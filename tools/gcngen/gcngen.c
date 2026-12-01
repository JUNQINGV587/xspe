/* SPDX-License-Identifier: GPL-3.0-or-later */
/* gcngen: the GCN description's generated Lisp from AMD's ISA reference guide.
     gcngen --text ISA.TXT --sha256 HEX --family gfx7 -o DIR
   ISA.TXT is `pdftotext -layout` of the guide's PDF (for gfx7: "AMD Sea Islands Series Instruction Set
   Architecture", Reference Guide, Revision 1.3, December 2013, whose SHA-256 the header names). Chapter 13,
   "Microcode Formats", is read: each format's fields (name, bits) and the encoding its ENCODING field fixes, each
   OP field's opcodes (number, name, the guide's one-line description). DIR/enc.lisp receives them:
     (defgcnformat sop2 :width 32 :encoding (30 2 2) :fields ((ssrc0 0 8) ...))
     (defgcnop s_add_u32 sop2 0 "D.u = S0.u + S1.u. SCC = carry out.")
   The field table's errors are mended by the errata below (src/isa/gcn/README.md, "Errata"), each found by a
   check the generator makes (fields that overlap or leave bits out); what it can't read is listed in
   DIR/unread.lisp with why. --family names the generation: gfx7 here; a gfx10 (RDNA) guide, whose chapter and
   format names differ, is a family of its own (src/isa/rdna), the same reader with its own section names and
   errata (k_families). */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char name[24]; int lo, w; } Field;
typedef struct { char name[48]; int num; char desc[400]; } Op;
typedef struct {
    char name[16];
    int width, enc_lo, enc_w, enc_val;
    Field f[24];
    int nf;
    Op* ops;
    int nops, cap;
} Fmt;

/* the generations the reader knows: where the formats are, what their duplicates are called */
typedef struct { const char* family; const char* chapter; } Family;
static const Family k_families[] = {{"gfx7", "Microcode Formats"}, {NULL, NULL}};

/* errata: a field the table gives wrongly (format, field, its bits as printed -> as meant) */
typedef struct { const char* fmt; const char* field; int lo, w, nlo, nw; const char* why; } Erratum;
static const Erratum k_errata[] = {
    {"smrd", "op", 21, 6, 22, 5, "G-1: OP [26:21] overlaps SDST [21:15]; the opcode is 5 bits, [26:22]"},
    {"vop3a", "src0", 32, 8, 32, 9, "G-2: SRC0 [39:32] is 9 bits as its enum(9) says, [40:32]"},
    {"vop3b", "src0", 32, 8, 32, 9, "G-2: as VOP3a's"},
    {"mubuf", "op", 8, 8, 18, 7, "G-3: OP [15:8] overlaps OFFSET [11:0] and the flags; the opcode is [24:18]"},
    {"vop3a", "src1", 40, 9, 41, 9, "G-4: the sources after SRC0 one bit low: SRC1 [49:41]"},
    {"vop3a", "src2", 49, 9, 50, 9, "G-4: SRC2 [58:50]"},
    {"vop3a", "omod", 58, 2, 59, 2, "G-4: OMOD [60:59]"},
    {"vop3a", "neg", 60, 4, 61, 3, "G-4: NEG [63:61], three bits as its enum(3)"},
    {"vop3b", "src1", 40, 9, 41, 9, "G-4"},
    {"vop3b", "src2", 49, 9, 50, 9, "G-4"},
    {"vop3b", "omod", 58, 2, 59, 2, "G-4"},
    {"vop3b", "neg", 60, 4, 61, 3, "G-4"},
    {NULL, NULL, 0, 0, 0, 0, NULL}};

/* errata: what the table leaves out (a field, or an ENCODING whose 'Must be' isn't printed) */
typedef struct { const char* fmt; const char* field; int lo, w, val; const char* why; } Missing;
static const Missing k_missing[] = {
    {"ds", "data1", 48, 8, -1, "G-5: DATA1 [55:48] is not in DS's table (the Description's second data operand)"},
    {"vop2", "encoding", 31, 1, 0, "G-6: VOP2's ENCODING row (bit 31, 0) has no field row"},
    {"mtbuf", "encoding", 26, 6, 58, "G-6: MTBUF's ENCODING [31:26] (1 1 1 0 1 0) has no 'Must be' line"},
    {NULL, NULL, 0, 0, 0, NULL}};

static Fmt fmts[64];
static int nfmts;
static char unread[1 << 16];

static void lower(char* d, const char* s, size_t cap) {
    size_t i;
    for (i = 0; s[i] && i + 1 < cap; ++i) d[i] = (char)tolower((unsigned char)s[i]);
    d[i] = 0;
}

static int is_noise(const char* l) {
    return strstr(l, "Copyright") || strstr(l, "A M D S") || strstr(l, "Copyright \xC2\xA9");
}

int main(int argc, char** argv) {
    const char *text = NULL, *sha = NULL, *dir = NULL, *family = "gfx7";
    FILE* in;
    static char line[4096];
    int i, in_chapter = 0, in_op = 0;
    Fmt* cur = NULL;
    Op* last = NULL;
    const Family* fam = NULL;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--text") && i + 1 < argc) text = argv[++i];
        else if (!strcmp(argv[i], "--sha256") && i + 1 < argc) sha = argv[++i];
        else if (!strcmp(argv[i], "--family") && i + 1 < argc) family = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc) dir = argv[++i];
    }
    for (i = 0; k_families[i].family; ++i)
        if (!strcmp(k_families[i].family, family)) fam = &k_families[i];
    if (!text || !sha || !dir || !fam) {
        fprintf(stderr, "usage: gcngen --text ISA.TXT --sha256 HEX --family gfx7 -o DIR\n");
        return 2;
    }
    in = fopen(text, "r");
    if (!in) return perror(text), 1;
    while (fgets(line, sizeof line, in)) {
        char name[64], rest[400];
        int hi, lo, n, num;
        line[strcspn(line, "\n")] = 0;
        /* the chapter itself (not its entry in the contents): its title alone on a line */
        if (!in_chapter) {
            const char* s = line;
            while (*s == ' ') ++s;
            if (!strcmp(s, fam->chapter)) in_chapter = 1;
            continue;
        }
        if (is_noise(line)) continue;
        if (sscanf(line, "Format %15s", name) == 1 && !strchr(line + 7, '.')) {
            char lname[16];
            lower(lname, name, sizeof lname);
            /* the second VOP3 (with SDST) is VOP3b, the first VOP3a, as the guide's text calls them */
            if (!strcmp(lname, "vop3")) {
                int seen = 0, k;
                for (k = 0; k < nfmts; ++k) seen |= !strcmp(fmts[k].name, "vop3a");
                strcpy(lname, seen ? "vop3b" : "vop3a");
            }
            cur = &fmts[nfmts++];
            memset(cur, 0, sizeof *cur);
            snprintf(cur->name, sizeof cur->name, "%s", lname);
            cur->width = 32;
            in_op = 0;
            last = NULL;
            continue;
        }
        if (!cur) continue;
        /* a field row: NAME [hi:lo], NAME [bit], or NAME bit enum(1) (MUBUF's 'GLC  14  enum(1)') */
        {
            char kind[16] = "";
            n = sscanf(line, " %63[A-Z0-9_] [%d:%d]", name, &hi, &lo);
            if (n == 2) lo = hi;
            if (n < 2 && sscanf(line, " %63[A-Z0-9_] %d %15s", name, &hi, kind) == 3 &&
                (!strncmp(kind, "enum(", 5) || !strncmp(kind, "int(", 4)))
                n = 3, lo = hi;
            if (n >= 2 && strlen(name) >= 2 && (int)(strspn(line, " ")) < 20 && cur->nf < 24) {
                Field* f = &cur->f[cur->nf++];
                int k;
                lower(f->name, name, sizeof f->name);
                f->lo = lo, f->w = hi - lo + 1;
                for (k = 0; k_errata[k].fmt; ++k)
                    if (!strcmp(k_errata[k].fmt, cur->name) && !strcmp(k_errata[k].field, f->name) &&
                        k_errata[k].lo == f->lo && k_errata[k].w == f->w)
                        f->lo = k_errata[k].nlo, f->w = k_errata[k].nw;
                if (f->lo + f->w > 32) cur->width = 64;
                in_op = !strcmp(f->name, "op");
                last = NULL;
                continue;
            }
        }
        /* the encoding: 'Must be 1 0 1 1.' after an ENCODING (or ENCODE) field */
        if (strstr(line, "Must be") && cur->nf &&
            (!strcmp(cur->f[cur->nf - 1].name, "encoding") || !strcmp(cur->f[cur->nf - 1].name, "encode"))) {
            const char* p = strstr(line, "Must be") + 7;
            int v = 0, bits = 0;
            for (; *p && *p != '.'; ++p)
                if (*p == '0' || *p == '1') v = v * 2 + (*p - '0'), ++bits;
            cur->enc_lo = cur->f[cur->nf - 1].lo, cur->enc_w = cur->f[cur->nf - 1].w, cur->enc_val = v;
            if (bits != cur->enc_w)
                snprintf(unread + strlen(unread), sizeof unread - strlen(unread),
                         "    (%s \"its ENCODING has %d bits, its value %d\")\n", cur->name, cur->enc_w, bits);
            continue;
        }
        /* an opcode: 'NUM  NAME: description' or 'NUM  NAME' */
        if (in_op && sscanf(line, " %d %63[A-Z0-9_]%399[^\n]", &num, name, rest) >= 2 && strchr(name, '_')) {
            Op* o;
            const char* r = strchr(line, name[0]);
            if (cur->nops == cur->cap) {
                cur->cap = cur->cap ? cur->cap * 2 : 64;
                cur->ops = (Op*)realloc(cur->ops, (size_t)cur->cap * sizeof *cur->ops);
                if (!cur->ops) return 1;
            }
            o = &cur->ops[cur->nops++];
            lower(o->name, name, sizeof o->name);
            o->num = num;
            r = strstr(line, name) + strlen(name);
            while (*r == ':' || *r == ' ') ++r;
            snprintf(o->desc, sizeof o->desc, "%s", r);
            last = o;
            continue;
        }
        /* a description's next line */
        if (in_op && last && line[0] == ' ') {
            const char* s = line;
            size_t l = strlen(last->desc);
            while (*s == ' ') ++s;
            if (*s && !isdigit((unsigned char)*s) && l + strlen(s) + 2 < sizeof last->desc)
                snprintf(last->desc + l, sizeof last->desc - l, "%s%s", l ? " " : "", s);
        }
    }
    fclose(in);
    for (i = 0; k_missing[i].fmt; ++i) {
        int k;
        for (k = 0; k < nfmts; ++k)
            if (!strcmp(fmts[k].name, k_missing[i].fmt)) {
                Fmt* f = &fmts[k];
                if (k_missing[i].val >= 0 && !strcmp(k_missing[i].field, "encoding")) {
                    f->enc_lo = k_missing[i].lo, f->enc_w = k_missing[i].w, f->enc_val = k_missing[i].val;
                } else if (f->nf < 24) {
                    Field* fl = &f->f[f->nf++];
                    snprintf(fl->name, sizeof fl->name, "%s", k_missing[i].field);
                    fl->lo = k_missing[i].lo, fl->w = k_missing[i].w;
                }
            }
    }
    {
        char path[1024];
        FILE* out;
        int k, j, nops = 0;
        snprintf(path, sizeof path, "%s/enc.lisp", dir);
        out = fopen(path, "w");
        if (!out) return perror(path), 1;
        fprintf(out, ";;;; enc.lisp - GCN (%s) microcode formats and opcodes\n", family);
        fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
        fprintf(out, ";;;; GENERATED by tools/gcngen (gcngen) from AMD's \"Sea Islands Series Instruction Set\n");
        fprintf(out, ";;;; Architecture\" Reference Guide, Revision 1.3, December 2013, chapter 13 (\"Microcode Formats\"),\n");
        fprintf(out, ";;;; whose PDF's SHA-256 is %s,\n", sha);
        fprintf(out, ";;;; with the errata of tools/gcngen (src/isa/gcn/README.md, \"Errata\").\n");
        fprintf(out, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target gcn-regen.\n\n(in-package :isa.gcn)\n\n");
        for (k = 0; k < nfmts; ++k) {
            Fmt* f = &fmts[k];
            unsigned long long covered = 0;
            fprintf(out, "(defgcnformat %s :width %d :encoding (%d %d %d)\n  :fields (", f->name, f->width, f->enc_lo,
                    f->enc_w, f->enc_val);
            for (j = 0; j < f->nf; ++j) {
                unsigned long long m = (f->f[j].w >= 64 ? ~0ull : ((1ull << f->f[j].w) - 1)) << f->f[j].lo;
                if (covered & m)
                    snprintf(unread + strlen(unread), sizeof unread - strlen(unread),
                             "    (%s \"field %s overlaps another\")\n", f->name, f->f[j].name);
                covered |= m;
                if (!strcmp(f->f[j].name, "encoding") || !strcmp(f->f[j].name, "encode")) continue;
                fprintf(out, "%s(%s %d %d)", j ? " " : "", f->f[j].name, f->f[j].lo, f->f[j].w);
            }
            fprintf(out, "))\n");
            if (covered != (f->width == 64 ? ~0ull : 0xFFFFFFFFull))
                fprintf(out, ";;; %s: bits #x%llx are no field's (reserved)\n", f->name,
                         (f->width == 64 ? ~0ull : 0xFFFFFFFFull) & ~covered);
        }
        fprintf(out, "\n");
        for (k = 0; k < nfmts; ++k)
            for (j = 0; j < fmts[k].nops; ++j) {
                const char* d = fmts[k].ops[j].desc;
                fprintf(out, "(defgcnop %s %s %d \"", fmts[k].ops[j].name, fmts[k].name, fmts[k].ops[j].num);
                for (; *d; ++d) {
                    if (*d == '"' || *d == '\\') fputc('\\', out);
                    fputc(*d, out);
                }
                fprintf(out, "\")\n");
                ++nops;
            }
        fprintf(out, "\n;;; %d formats, %d opcodes\n", nfmts, nops);
        fclose(out);
        snprintf(path, sizeof path, "%s/unread.lisp", dir);
        out = fopen(path, "w");
        if (!out) return perror(path), 1;
        fprintf(out, ";;;; unread.lisp - what gcngen did not read of the GCN (%s) formats, with why\n", family);
        fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n;;;; GENERATED by tools/gcngen; see enc.lisp's header.\n\n");
        fprintf(out, "(in-package :isa.gcn)\n\n(defparameter *gcn-unread*\n  '(\n%s", unread);
        /* the semantics: the opcodes' descriptions are kept (enc.lisp), not yet read into bodies */
        fprintf(out, "    (:semantics \"the opcodes' descriptions (enc.lisp) are not transliterated into bodies yet\")\n    ))\n");
        fclose(out);
        fprintf(stderr, "gcngen: %d formats, %d opcodes\n", nfmts, nops);
    }
    return 0;
}
