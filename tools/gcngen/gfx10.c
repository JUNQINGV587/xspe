/* SPDX-License-Identifier: GPL-3.0-or-later */
/* gcngen --family gfx10: RDNA's opcode tables from AMD's RDNA guides.
     gcngen --text ISA.TXT --sha256 HEX --family gfx10 --model rdna1|rdna2 -o DIR
   ISA.TXT is `pdftotext -layout` of the guide k_guides names for MODEL: AMD's '"RDNA 1.0" Instruction Set
   Architecture Reference Guide', 25 September 2020 [RDNA1ISA], or '"RDNA 2" Instruction Set Architecture Reference
   Guide', 30 November 2020 [RDNA2ISA]. Both print, in chapter 13, "Microcode Formats", one opcode table for each
   family ("Table 64. SOP2 Opcodes" ... "Table 105. SCRATCH Opcodes" in RDNA 2's) in two columns of 'NUMBER NAME'. VINTRP has no such table: its three
   opcodes are read from chapter 12.11's ("0 V_INTERP_P1_F32 ..."). DIR/MODEL.lisp receives one line for each
   instruction, (defrdnaenc s_add_u32 sop2 0), for src/isa/rdna/defrdna.lisp. MODEL names the opcode table (a
   model's :opcodes, src/isa/rdna/model). The encoding families themselves are
   hand-written (src/isa/rdna/formats.lisp). A VOP1, VOP2, VOPC or VINTRP opcode also has a VOP3 form whose opcode
   is the guide's offset from it (12.7.1 ...); those are not in the tables, and formats.lisp declares the offsets.
   The checks: a table names an opcode two times with different names, or a name in two families (said on stderr
   and in the file, never dropped silently). */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gfx10.h"

typedef struct { char fmt[16]; char name[48]; int num; } Enc;

/* the guides: an opcode table's name, the guide's title and key for the generated file's header */
typedef struct { const char *model, *title, *key; } Guide;
static const Guide k_guides[] = {
    {"rdna1", "\"RDNA 1.0\" Instruction Set Architecture Reference Guide, 25 September 2020", "RDNA1ISA"},
    {"rdna2", "\"RDNA 2\" Instruction Set Architecture Reference Guide, 30 November 2020", "RDNA2ISA"},
    {NULL, NULL, NULL}};
static Enc encs[4096];
static int nencs;

/* the tables' titles ("SOP2", "VOP3A", "GLOBAL") to the families of formats.lisp */
static const char* const k_fams[] = {"SOP2", "SOPK", "SOP1", "SOPC", "SOPP", "SMEM", "VOP2", "VOP1", "VOPC",
                                     "VOP3A", "VOP3B", "VOP3P", "DS", "MTBUF", "MUBUF", "MIMG", "FLAT", "GLOBAL",
                                     "SCRATCH", NULL};

static void lower(char* d, const char* s, size_t cap) {
    size_t i;
    for (i = 0; s[i] && i + 1 < cap; ++i) d[i] = (char)tolower((unsigned char)s[i]);
    d[i] = 0;
}

static int is_name(const char* t) {
    if (!isupper((unsigned char)t[0]) || !strchr(t, '_')) return 0;
    for (; *t; ++t)
        if (!isupper((unsigned char)*t) && !isdigit((unsigned char)*t) && *t != '_') return 0;
    return 1;
}

static int is_num(const char* t) {
    if (!*t) return 0;
    for (; *t; ++t)
        if (!isdigit((unsigned char)*t)) return 0;
    return 1;
}

static void add(const char* fmt, const char* name, int num, FILE* note) {
    char lname[48];
    int k;
    lower(lname, name, sizeof lname);
    for (k = 0; k < nencs; ++k) {
        if (!strcmp(encs[k].fmt, fmt) && encs[k].num == num) {
            if (strcmp(encs[k].name, lname))
                fprintf(note, ";;; %s opcode %d is named %s and %s: the first kept\n", fmt, num, encs[k].name, lname);
            return; /* a table printed again */
        }
        if (!strcmp(encs[k].name, lname)) {
            fprintf(note, ";;; %s is in %s (%d) and %s (%d): the first kept\n", lname, encs[k].fmt, encs[k].num, fmt,
                    num);
            return;
        }
    }
    if (nencs == (int)(sizeof encs / sizeof *encs)) exit(1);
    snprintf(encs[nencs].fmt, sizeof encs[nencs].fmt, "%s", fmt);
    snprintf(encs[nencs].name, sizeof encs[nencs].name, "%s", lname);
    encs[nencs++].num = num;
}

int gfx10_main(const char* text, const char* sha, const char* dir, const char* model) {
    static char line[4096];
    char fmt[16] = "", path[1024];
    int in13 = 0, in_vintrp = 0, k, tfirst = 0, tlast = 0;
    const Guide* g = NULL;
    for (k = 0; k_guides[k].model; ++k)
        if (!strcmp(k_guides[k].model, model)) g = &k_guides[k];
    if (!g) return fprintf(stderr, "gcngen: no RDNA guide for --model %s\n", model), 2;
    FILE *in, *out, *notes;
    in = fopen(text, "r");
    if (!in) return perror(text), 1;
    notes = tmpfile();
    if (!notes) return perror("tmpfile"), 1;
    while (fgets(line, sizeof line, in)) {
        char title[64];
        int tn;
        line[strcspn(line, "\n")] = 0;
        /* chapter 12.11: VINTRP's opcodes (no table of chapter 13 has them) */
        if (!strncmp(line, "12.11. VINTERP Instructions", 27)) in_vintrp = 1;
        else if (!strncmp(line, "12.11.1.", 8) || !strncmp(line, "12.12.", 6)) in_vintrp = 0;
        else if (in_vintrp) {
            int num;
            char name[64];
            if (sscanf(line, "%d %63s", &num, name) == 2 && is_name(name)) add("vintrp", name, num, notes);
            continue;
        }
        if (!strncmp(line, "Chapter 13. Microcode Formats", 29)) in13 = 1;
        if (!in13) continue;
        /* a table's title, centred: 'Table 64. SOP2 Opcodes' opens one, any other title closes it */
        {
            const char* s = line;
            while (*s == ' ') ++s;
            if (sscanf(s, "Table %d. %63[^\n]", &tn, title) == 2) {
                char fam[16];
                fmt[0] = 0;
                if (sscanf(title, "%15s Opcodes", fam) == 1 && strstr(title, " Opcodes"))
                    for (k = 0; k_fams[k]; ++k)
                        if (!strcmp(k_fams[k], fam)) {
                            lower(fmt, fam, sizeof fmt);
                            if (!tfirst) tfirst = tn;
                            tlast = tn;
                        }
                continue;
            }
        }
        if (!fmt[0]) continue;
        /* a row: 'NUM NAME [NUM NAME]'; the page breaks and the column titles are not rows */
        {
            char tok[8][64];
            int nt = 0, i;
            const char* p = line;
            while (nt < 8) {
                int len = 0;
                while (*p == ' ') ++p;
                if (!*p) break;
                while (p[len] && p[len] != ' ') ++len;
                snprintf(tok[nt++], sizeof tok[0], "%.*s", len < 63 ? len : 63, p);
                p += len;
            }
            for (i = 0; i + 1 < nt; ++i)
                if (is_num(tok[i]) && is_name(tok[i + 1])) add(fmt, tok[i + 1], atoi(tok[i]), notes), ++i;
        }
    }
    fclose(in);
    snprintf(path, sizeof path, "%s/%s.lisp", dir, model);
    out = fopen(path, "w");
    if (!out) return perror(path), 1;
    fprintf(out, ";;;; %s.lisp - the RDNA opcode table :%s, one line for each instruction\n", model, model);
    fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(out, ";;;; GENERATED by tools/gcngen (gfx10.c) from AMD's %s\n", g->title);
    fprintf(out, ";;;; [%s], chapter 13's opcode tables (Tables %d-%d) and chapter 12.11's VINTRP opcodes;\n", g->key,
            tfirst, tlast);
    fprintf(out, ";;;; the PDF's SHA-256 is %s.\n", sha);
    fprintf(out, ";;;; EXP, the one instruction with no opcode field, is formats.lisp's.\n");
    fprintf(out, ";;;; The VOP3 forms of VOP1, VOP2, VOPC and VINTRP opcodes are formats.lisp's (DEFRDNAVOP3).\n");
    fprintf(out, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target rdna-regen.\n\n(in-package :isa.rdna)\n");
    {
        char last[16] = "";
        rewind(notes);
        while (fgets(line, sizeof line, notes)) fputs(line, out);
        for (k = 0; k < nencs; ++k) {
            if (strcmp(last, encs[k].fmt)) fprintf(out, "\n"), snprintf(last, sizeof last, "%s", encs[k].fmt);
            fprintf(out, "(defrdnaenc %s %s %d)\n", encs[k].name, encs[k].fmt, encs[k].num);
        }
    }
    fprintf(out, "\n;;; %d instructions\n", nencs);
    fclose(out);
    fclose(notes);
    fprintf(stderr, "gcngen: %s: %d instructions\n", model, nencs);
    return 0;
}
