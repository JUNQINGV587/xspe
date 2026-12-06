/* SPDX-License-Identifier: GPL-3.0-or-later */
/* r7gen: the R700 description's generated Lisp from AMD's R700-Family ISA guide.
     r7gen --text ISA.TXT --sha256 HEX -o ENC.LISP
   ISA.TXT is `pdftotext -layout` of "R700-Family Instruction Set Architecture", Revision 1.0a, whose SHA-256
   the header names. Chapter 10, "Microcode Formats", is read: each format's doubleword (CF_WORD0 ...
   MEM_DSR_WORD2) with its fields (name, bits) and, under each enumerated field, its values (number, name, the
   guide's description). ENC.LISP receives them:
     (defr7format cf_word1 :fields ((pop_count 0 3) (cf_const 3 5) ...))
     (defr7enum cf_word1 (cf_inst) 0 cf_inst_nop "perform no operation.")
   with the fields whose rows the table prints together above the values (SRC0_SEL and SRC1_SEL share them).
   A format's fields are checked: two that overlap, or a field past bit 31, stop the generator naming them;
   the bits no field has are printed as reserved. A table's error is mended by the errata below
   (src/isa/r700/README.md, "Errata"), each found by these checks. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { char name[40]; int lo, w; } Field;
typedef struct { char field[200]; int num; char name[64]; char desc[400]; } Enum;
typedef struct { char name[40]; Field f[40]; int nf; } Fmt;

static Fmt g_fmts[48];
static int g_nfmts;
static Enum* g_enums;
static int g_nenums, g_capenums;
static char g_notes[4096];

/* errata: a field the table gives wrongly (format, field, its bits as printed -> as meant) */
typedef struct { const char* fmt; const char* field; int lo, w, nlo, nw; const char* why; } Erratum;
static const Erratum k_errata[] = {{NULL, NULL, 0, 0, 0, 0, NULL}};

/* errata: a value's name the table misprints (as printed -> as meant) */
typedef struct { const char* printed; const char* meant; const char* why; } NameErratum;
static const NameErratum k_name_errata[] = {
    {"OP3_INST_CMNDGT_INT", "OP3_INST_CNDGT_INT", "R-1: chapter 4's table of instructions (4.4) names it CNDGT_INT"},
    {NULL, NULL, NULL}};

static void lower(char* d, const char* s, size_t cap) {
    size_t i;
    for (i = 0; s[i] && i + 1 < cap; ++i) d[i] = (char)tolower((unsigned char)s[i]);
    d[i] = 0;
}

/* a page's header or footer: the copyright, the running title, "(Cont.)", a page number 10-N first or last */
static int is_noise(const char* l) {
    const char *p = l, *e = l + strlen(l);
    int n;
    if (strstr(l, "Copyright") || strstr(l, "A T I R 7") || strstr(l, "AT I R 7") || strstr(l, "(Cont.)")) return 1;
    while (*p == ' ') ++p;
    while (e > p && e[-1] == ' ') --e;
    if (sscanf(p, "10-%d%n", &n, &n) == 1 && (p[n] == ' ' || !p[n])) return 1;
    while (e > p && isdigit((unsigned char)e[-1])) --e;
    return e - p >= 3 && !strncmp(e - 3, "10-", 3) && e[-4] == ' ';
}

/* a field row: NAME [(ABBR)] BITS [int(n)|enum(n)|Reserved], BITS [hi:lo], hi:lo or n -> 1, with name, lo, w */
static int field_row(const char* l, char* name, size_t cap, int* lo, int* w) {
    const char* p = l;
    size_t k = 0;
    int hi, low, n;
    char tail[64];
    while (*p == ' ') ++p;
    if (p - l < 8 || p - l > 22 || !isupper((unsigned char)*p)) return 0;
    while ((isupper((unsigned char)*p) || isdigit((unsigned char)*p) || *p == '_') && k + 1 < cap) name[k++] = *p++;
    name[k] = 0;
    if (k < 2 || *p != ' ') return 0;
    while (*p == ' ') ++p;
    if (*p == '(') {
        while (*p && *p != ')') ++p;
        if (*p != ')') return 0;
        ++p;
        while (*p == ' ') ++p;
    }
    if (sscanf(p, "[%d:%d]%n", &hi, &low, &n) == 2 || sscanf(p, "%d:%d%n", &hi, &low, &n) == 2) {
    } else if (sscanf(p, "%d%n", &hi, &n) == 1) {
        low = hi;
    } else
        return 0;
    p += n;
    if (*p && *p != ' ') return 0;
    while (*p == ' ') ++p;
    tail[0] = 0;
    sscanf(p, "%63s", tail);
    if (tail[0] && strncmp(tail, "int(", 4) && strncmp(tail, "enum(", 5) && strcmp(tail, "Reserved")) return 0;
    if (hi < low || hi > 31) return 0;
    *lo = low, *w = hi - low + 1;
    return 1;
}

static Enum* add_enum(const char* field, int num, const char* name, const char* desc) {
    Enum* e;
    if (g_nenums == g_capenums) {
        g_capenums = g_capenums ? g_capenums * 2 : 256;
        g_enums = (Enum*)realloc(g_enums, (size_t)g_capenums * sizeof *g_enums);
        if (!g_enums) exit(1);
    }
    e = &g_enums[g_nenums++];
    snprintf(e->field, sizeof e->field, "%s", field);
    e->num = num;
    lower(e->name, name, sizeof e->name);
    snprintf(e->desc, sizeof e->desc, "%s", desc);
    return e;
}

static void put_string(FILE* o, const char* s) {
    fputc('"', o);
    for (; *s; ++s) {
        if (*s == '"' || *s == '\\') fputc('\\', o);
        fputc(*s, o);
    }
    fputc('"', o);
}

int main(int argc, char** argv) {
    const char *text = NULL, *sha = NULL, *out = NULL;
    static char line[4096];
    FILE *in, *o;
    int i, in_chapter = 0, nfields = 0, gfirst = 0, just_field = 0;
    Fmt* cur = NULL;
    Field* last = NULL;
    Enum* elast = NULL;
    int* fmt_of_enum = NULL;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--text") && i + 1 < argc) text = argv[++i];
        else if (!strcmp(argv[i], "--sha256") && i + 1 < argc) sha = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc) out = argv[++i];
        else {
            fprintf(stderr, "r7gen: an argument it does not take: %s\n", argv[i]);
            return 2;
        }
    }
    if (!text || !sha || !out) {
        fprintf(stderr, "usage: r7gen --text ISA.TXT --sha256 HEX -o ENC.LISP\n");
        return 2;
    }
    in = fopen(text, "r");
    if (!in) return perror(text), 1;
    fmt_of_enum = NULL;
    while (fgets(line, sizeof line, in)) {
        char name[64], fname[40];
        int lo, w, num, n;
        line[strcspn(line, "\n")] = 0;
        /* the chapter itself: its "Summary of Microcode Formats" table, not the contents' entry */
        if (!in_chapter) {
            if (strstr(line, "Table 10.1") && strstr(line, "Summary of Microcode Formats")) in_chapter = 1;
            continue;
        }
        if (!strncmp(line, "Appendix A", 10)) break;
        if (is_noise(line)) continue;
        if (sscanf(line, "Instructions %39s", fname) == 1) {
            if (g_nfmts == 48) return fprintf(stderr, "r7gen: more than 48 formats\n"), 1;
            cur = &g_fmts[g_nfmts++];
            memset(cur, 0, sizeof *cur);
            gfirst = 0, just_field = 0;
            lower(cur->name, fname, sizeof cur->name);
            last = NULL, elast = NULL;
            continue;
        }
        if (!cur) continue;
        if (!strncmp(line, "Related", 7) || !strncmp(line, "Description", 11)) {
            last = NULL, elast = NULL;
            continue;
        }
        if (field_row(line, name, sizeof name, &lo, &w)) {
            char lname[40];
            Field* again = NULL;
            if (!strcmp(name, "Reserved")) continue;
            /* a field's row printed again at the top of a page, under "(Cont.)": its values go on */
            lower(lname, name, sizeof lname);
            for (i = 0; i < cur->nf; ++i)
                if (!strcmp(cur->f[i].name, lname)) again = &cur->f[i];
            if (again) {
                if (again->lo != lo || again->w != w)
                    snprintf(g_notes + strlen(g_notes), sizeof g_notes - strlen(g_notes),
                             ";;; %s: %s printed again as [%d:%d] on a later page; its first row's [%d:%d] kept\n",
                             cur->name, lname, lo + w - 1, lo, again->lo + again->w - 1, again->lo);
                last = again, elast = NULL, gfirst = (int)(again - cur->f), just_field = 1;
                continue;
            }
            if (cur->nf == 40) return fprintf(stderr, "r7gen: %s has more than 40 fields\n", cur->name), 1;
            if (!just_field) gfirst = cur->nf;
            last = &cur->f[cur->nf++];
            lower(last->name, name, sizeof last->name);
            last->lo = lo, last->w = w;
            for (i = 0; k_errata[i].fmt; ++i)
                if (!strcmp(k_errata[i].fmt, cur->name) && !strcmp(k_errata[i].field, last->name) &&
                    k_errata[i].lo == lo && k_errata[i].w == w)
                    last->lo = k_errata[i].nlo, last->w = k_errata[i].nw;
            elast = NULL;
            ++nfields;
            just_field = 1;
            continue;
        }
        /* a field name continued on the next line: '_MASK (UEM)', 'AM', 'ODE (WQM)' */
        if (last && !elast) {
            const char* p = line;
            const char* q;
            while (*p == ' ') ++p;
            for (q = p; isupper((unsigned char)*q) || isdigit((unsigned char)*q) || *q == '_'; ++q) {}
            while (*q == ' ') ++q;
            if (*q == '(') q = strchr(q, ')') ? strchr(q, ')') + 1 : q;
            while (*q == ' ') ++q;
            if (q > p && !*q && (isupper((unsigned char)*p) || *p == '_')) {
                char rest[40];
                size_t k = 0;
                while ((isupper((unsigned char)*p) || isdigit((unsigned char)*p) || *p == '_') && k + 1 < sizeof rest)
                    rest[k++] = (char)tolower((unsigned char)*p++);
                rest[k] = 0;
                strncat(last->name, rest, sizeof last->name - strlen(last->name) - 1);
                continue;
            }
        }
        /* a value of the last field: 'N  NAME: description' or 'N  NAME' */
        if (last && sscanf(line, " %d %63[A-Za-z0-9_]%n", &num, name, &n) == 2 && isupper((unsigned char)name[0]) &&
            strchr(name, '_')) {
            const char* r = line + n;
            char group[200] = "";
            int g;
            /* the values of the fields printed together above them (SRC0_SEL and SRC1_SEL share theirs) */
            for (g = gfirst; g < cur->nf; ++g)
                snprintf(group + strlen(group), sizeof group - strlen(group), "%s%s", g > gfirst ? " " : "",
                         cur->f[g].name);
            while (*r == ':' || *r == ' ') ++r;
            for (g = 0; k_name_errata[g].printed; ++g)
                if (!strcmp(name, k_name_errata[g].printed)) snprintf(name, sizeof name, "%s", k_name_errata[g].meant);
            elast = add_enum(group, num, name, r);
            just_field = 0;
            fmt_of_enum = (int*)realloc(fmt_of_enum, (size_t)g_nenums * sizeof *fmt_of_enum);
            if (!fmt_of_enum) return 1;
            fmt_of_enum[g_nenums - 1] = g_nfmts - 1;
            continue;
        }
        {
            /* a format alone on its line ("enum(3)", set off from its row): no break in a group */
            char fmt[16], extra[2];
            if (sscanf(line, " %15[a-z](%*d)%1s", fmt, extra) == 1 && (!strcmp(fmt, "int") || !strcmp(fmt, "enum")))
                continue;
        }
        if (line[0]) just_field = 0;
        /* a value's description, continued */
        if (elast && line[0] == ' ') {
            const char* s = line;
            size_t l = strlen(elast->desc);
            while (*s == ' ') ++s;
            if (*s && !isdigit((unsigned char)*s) && l + strlen(s) + 2 < sizeof elast->desc)
                snprintf(elast->desc + l, sizeof elast->desc - l, "%s%s", l ? " " : "", s);
            continue;
        }
    }
    fclose(in);
    if (!g_nfmts) return fprintf(stderr, "r7gen: %s has no chapter 10 formats: not the R700 guide's text\n", text), 1;
    o = fopen(out, "w");
    if (!o) return perror(out), 1;
    fprintf(o, ";;;; enc.lisp - the R700 family's microcode formats and their enumerations (generated, do not edit)\n");
    fprintf(o, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(o, ";;;; GENERATED by tools/r7gen (r7gen) from AMD's \"R700-Family Instruction Set Architecture\",\n");
    fprintf(o, ";;;; Revision 1.0a [R700ISA], chapter 10 (\"Microcode Formats\"), whose PDF's SHA-256 is\n;;;; %s,\n", sha);
    fprintf(o, ";;;; with the errata of tools/r7gen (src/isa/r700/README.md, \"Errata\").\n");
    fprintf(o, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target r700-regen.\n\n(in-package :isa.r700)\n\n");
    for (i = 0; i < g_nfmts; ++i) {
        Fmt* f = &g_fmts[i];
        unsigned long long covered = 0;
        int j;
        fprintf(o, "(defr7format %s\n  :fields (", f->name);
        for (j = 0; j < f->nf; ++j) {
            unsigned long long m = ((1ull << f->f[j].w) - 1) << f->f[j].lo;
            if (covered & m) {
                fprintf(stderr, "r7gen: %s: field %s [%d:%d] overlaps another\n", f->name, f->f[j].name,
                        f->f[j].lo + f->f[j].w - 1, f->f[j].lo);
                return 1;
            }
            covered |= m;
            fprintf(o, "%s(%s %d %d)", j ? " " : "", f->f[j].name, f->f[j].lo, f->f[j].w);
        }
        fprintf(o, "))\n");
        if (covered != 0xFFFFFFFFull) fprintf(o, ";;; %s: bits #x%llx are no field's (reserved)\n", f->name, 0xFFFFFFFFull & ~covered);
    }
    fprintf(o, "%s\n", g_notes);
    for (i = 0; i < g_nenums; ++i) {
        fprintf(o, "(defr7enum %s (%s) %d %s ", g_fmts[fmt_of_enum[i]].name, g_enums[i].field, g_enums[i].num,
                g_enums[i].name);
        put_string(o, g_enums[i].desc);
        fprintf(o, ")\n");
    }
    fprintf(o, "\n;;; %d formats, %d fields, %d enumerated values\n", g_nfmts, nfields, g_nenums);
    fclose(o);
    fprintf(stderr, "r7gen: %d formats, %d fields, %d enumerated values\n", g_nfmts, nfields, g_nenums);
    return 0;
}
