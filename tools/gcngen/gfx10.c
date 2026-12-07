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
   and in the file, never dropped silently).
   With --sem it also reads chapter 12's ALU sections (12.1-12.4 SOP2 SOPK SOP1 SOPC, 12.7-12.9 VOP2 VOP1 VOPC,
   12.12 VOP3A & VOP3B): each opcode's pseudo-code ("D.u32 = S0.u32 + S1.u32.") through sem.c into
   DIR/sem-MODEL.lisp, (defrdnasem v_add_nc_u32 32 (rdna-d ...)) for src/isa/rdna/sem.lisp, and what it could not
   read, with why, into DIR/unread-MODEL.lisp. An opcode's row is 'NUMBER NAME description' (a long name wraps
   to the next line under itself); its pseudo-code is the lines that start with a statement (D. D[ SCC VCC EXEC
   if ...) and those indented under them, its prose the rest; comments (//) are dropped. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gfx10.h"
#include "sem.h"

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

/* ---- --sem: chapter 12's pseudo-code ---------------------------------------------------------------------- */

/* chapter 12's ALU sections and the family name of each (gen/sem-MODEL.lisp's comments) */
static const char* const k_sem_sections[][2] = {{"12.1. SOP2", "sop2"}, {"12.2. SOPK", "sopk"},
                                                {"12.3. SOP1", "sop1"}, {"12.4. SOPC", "sopc"},
                                                {"12.7. VOP2", "vop2"}, {"12.8. VOP1", "vop1"},
                                                {"12.9. VOPC", "vopc"}, {"12.12. VOP3A", "vop3"}, {NULL, NULL}};

static int code_start(const char* t) {
    static const char* const k[] = {"D.", "D[", "D =", "SCC", "VCC", "EXEC", "if ", "if(", "else", "elsif", "endif",
                                    "for ", "endfor", "tmp", "break", NULL};
    int i;
    for (i = 0; k[i]; ++i)
        if (!strncmp(t, k[i], strlen(k[i]))) return 1;
    return 0;
}

typedef struct {
    char name[48], fmt[8];
    char code[2048];
    int desc_col, in_code, code_ended;
} SemOp;

static char sem_unread[1 << 17];
static int nsem, nunread;
static char sem_seen[2048][48];
static int nseen;

static void sem_flush(SemOp* op, FILE* out) {
    int k;
    if (!op->name[0]) return;
    if (strlen(sem_unread) + 512 > sizeof sem_unread) {
        fprintf(stderr, "gcngen: the unread list is past its %zu bytes at %s\n", sizeof sem_unread, op->name);
        exit(1);
    }
    for (k = 0; k < nseen; ++k)
        if (!strcmp(sem_seen[k], op->name)) return; /* a VOP3 row of an opcode read before */
    if (nseen == (int)(sizeof sem_seen / sizeof *sem_seen)) {
        fprintf(stderr, "gcngen: more than %d opcodes in chapter 12 at %s\n", nseen, op->name);
        exit(1);
    }
    snprintf(sem_seen[nseen++], sizeof sem_seen[0], "%s", op->name);
    if (!op->code[0]) {
        snprintf(sem_unread + strlen(sem_unread), sizeof sem_unread - strlen(sem_unread),
                 "    (:sem %s \"%s: no pseudo-code, prose only\")\n", op->name, op->fmt);
        ++nunread;
    } else if (sem_read(out, op->name, op->fmt, op->code))
        ++nsem;
    else {
        char w[300];
        size_t l = 0;
        const char* p;
        for (p = sem_why(); *p && l + 2 < sizeof w; ++p) {
            if (*p == '"' || *p == '\\') w[l++] = '\\';
            w[l++] = *p;
        }
        w[l] = 0;
        snprintf(sem_unread + strlen(sem_unread), sizeof sem_unread - strlen(sem_unread),
                 "    (:sem %s \"%s: %s\")\n", op->name, op->fmt, w);
        ++nunread;
    }
    op->name[0] = 0;
}

static void sem_code_add(SemOp* op, const char* t) {
    char buf[512];
    char* c;
    snprintf(buf, sizeof buf, "%s", t);
    if ((c = strstr(buf, "//"))) *c = 0;
    c = buf + strlen(buf);
    while (c > buf && c[-1] == ' ') *--c = 0;
    if (!buf[0]) return;
    if (op->code[0] && strlen(op->code) + 1 < sizeof op->code) strcat(op->code, " ");
    if (strlen(op->code) + strlen(buf) < sizeof op->code) strcat(op->code, buf);
}

static int gfx10_sem(const char* text, const char* sha, const char* dir, const char* model, const char* title,
                     const char* key) {
    static char line[4096];
    char path[1024];
    const char* fmt = NULL;
    int in12 = 0, name_col = 0, k;
    SemOp op;
    FILE *in, *out, *un;
    memset(&op, 0, sizeof op);
    in = fopen(text, "r");
    if (!in) return perror(text), 1;
    snprintf(path, sizeof path, "%s/sem-%s.lisp", dir, model);
    out = fopen(path, "w");
    if (!out) return perror(path), 1;
    sem_family("rdna");
    fprintf(out, ";;;; sem-%s.lisp - RDNA (:%s) opcodes' semantics, read from the guide's pseudo-code\n", model, model);
    fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(out, ";;;; GENERATED by tools/gcngen (gfx10.c, sem.c) from AMD's %s\n", title);
    fprintf(out, ";;;; [%s], chapter 12's ALU sections (12.1-12.4, 12.7-12.9, 12.12); the PDF's SHA-256 is\n", key);
    fprintf(out, ";;;; %s.\n", sha);
    fprintf(out, ";;;; One lane's semantics in the core vocabulary and the RDNA forms of src/isa/rdna/sem.lisp.\n");
    fprintf(out, ";;;; What is not read is in unread-%s.lisp (:sem NAME why). Do not edit: build with\n", model);
    fprintf(out, ";;;; -DXSPE_REGEN=ON and run the target rdna-regen.\n\n(in-package :isa.rdna)\n\n");
    while (fgets(line, sizeof line, in)) {
        const char* t = line;
        int col;
        line[strcspn(line, "\n")] = 0;
        if (!strncmp(line, "Chapter 12.", 11)) in12 = 1;
        if (!strncmp(line, "Chapter 13.", 11)) break;
        if (!in12) continue;
        /* a section's title (a page's footer repeats it with "N of M") */
        if (!strncmp(line, "12.", 3) && !strstr(line, " of ")) {
            sem_flush(&op, out);
            fmt = NULL;
            for (k = 0; k_sem_sections[k][0]; ++k)
                if (!strncmp(line, k_sem_sections[k][0], strlen(k_sem_sections[k][0]))) fmt = k_sem_sections[k][1];
            continue;
        }
        if (!fmt) continue;
        if (strstr(line, " of 283") || strstr(line, "Instruction Set Architecture") || strstr(line, "Opcode ")) continue;
        while (*t == ' ') ++t;
        col = (int)(t - line);
        if (!*t) continue;
        /* an opcode's row: NUMBER NAME [description] */
        if (col == 0 && isdigit((unsigned char)*t)) {
            int num, used = 0;
            char name[48];
            if (sscanf(t, "%d %47s%n", &num, name, &used) == 2 && is_name(name)) {
                const char* d;
                sem_flush(&op, out);
                lower(op.name, name, sizeof op.name);
                snprintf(op.fmt, sizeof op.fmt, "%s", fmt);
                op.code[0] = 0;
                op.in_code = op.code_ended = 0;
                name_col = (int)(strstr(t, name) - line);
                d = t + used;
                while (*d == ' ') ++d;
                op.desc_col = (int)(d - line);
                if (*d && code_start(d)) op.in_code = 1, sem_code_add(&op, d);
                continue;
            }
        }
        if (!op.name[0]) continue;
        /* a long name's end, under it: 'V_FMAC_LEGACY_F3' then '2' */
        if (col == name_col && col < op.desc_col) {
            char rest[48];
            int used = 0;
            if (sscanf(t, "%47[A-Z0-9_]%n", rest, &used) == 1) {
                char lrest[48];
                lower(lrest, rest, sizeof lrest);
                if (strlen(op.name) + strlen(lrest) < sizeof op.name) strcat(op.name, lrest);
                t += used;
                while (*t == ' ') ++t;
                col = (int)(t - line);
                if (!*t) continue;
            }
        }
        if (op.code_ended) continue;
        if (code_start(t)) op.in_code = 1, sem_code_add(&op, t);
        else if (op.in_code && col > op.desc_col) sem_code_add(&op, t);
        else if (op.in_code) op.code_ended = 1; /* prose after the pseudo-code: examples, notes */
    }
    sem_flush(&op, out);
    fclose(in);
    fprintf(out, "\n;;; %d opcodes' semantics read, %d not (unread-%s.lisp)\n", nsem, nunread, model);
    fclose(out);
    snprintf(path, sizeof path, "%s/unread-%s.lisp", dir, model);
    un = fopen(path, "w");
    if (!un) return perror(path), 1;
    fprintf(un, ";;;; unread-%s.lisp - what gcngen did not read of the RDNA (:%s) pseudo-code, with why\n", model, model);
    fprintf(un, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(un, ";;;; GENERATED by tools/gcngen (gfx10.c, sem.c) with sem-%s.lisp; do not edit.\n\n", model);
    fprintf(un, "(in-package :isa.rdna)\n\n(defparameter *rdna-unread-%s*\n  '(\n%s    ))\n", model, sem_unread);
    fclose(un);
    fprintf(stderr, "gcngen: %s: semantics of %d opcodes, %d unread\n", model, nsem, nunread);
    return 0;
}

int gfx10_main(const char* text, const char* sha, const char* dir, const char* model, int sem) {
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
    return sem ? gfx10_sem(text, sha, dir, model, g->title, g->key) : 0;
}
