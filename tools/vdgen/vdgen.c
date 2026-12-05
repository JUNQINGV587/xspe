/* SPDX-License-Identifier: GPL-3.0-or-later */
/* vdgen: the Voodoo description's generated Lisp from 3dfx's specifications.
     vdgen --text SPEC.TXT --sha256 HEX --model sst1|voodoo2 -o DIR
   SPEC.TXT is `pdftotext -layout` of the specification's PDF: for sst1 "SST-1 (a.k.a. Voodoo Graphics) High
   Performance Graphics Engine for 3D Game Acceleration", Revision 1.61, December 1, 1999 [SST1]; for voodoo2
   "Voodoo2 Graphics High Performance Graphics Engine for 3D Game Acceleration", Revision 1.16, December 1, 1999
   [V2SPEC]. Two parts of section 5 ("Memory Mapped Register Set") are read:

   - the register table (the first one, "when triangle registers address aliasing (remapping) is disabled"): a row
     each, its columns two or more spaces apart: name, address "0xHHH(D)", bits, chip, R/W, sync or pipelined /
     FIFO, description. A row that continues on the next lines gives a range's end ("to" then "0xHHH(D)"), other
     bits ("or" then "26:0") or more description. DIR/<model>.lisp receives
       (vd-register-table <model> ("status" #x000 #x000 "31:0" "FBI" "R/W" "No / Yes" "SST-1 Status") ...)
   - every bit table of the section (a line "Bit  Description" or "Bit  Name  Description", then rows that start
     with a bit or a range "hi:lo"), with the section it is in and the line just before its header when that
     line names the registers (no sentence):
       (vd-bit-table <model> "5.16" "fbzColorPath Register" "" ((1 0 "RGB Select (0=Iterated RGB, ...") ...))
     A row's text is its first 72 characters, spaces squeezed.
   The page headers and footers are skipped. Nothing is mended: tests/isa/voodoo checks the hand-written fields
   of src/isa/voodoo/fields.lisp against these rows. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXL 400
static char** g_lines;
static int g_n;

static void die(const char* m, const char* a) {
    fprintf(stderr, "vdgen: %s%s\n", m, a ? a : "");
    exit(1);
}

/* a copy of S on the heap. strdup is POSIX, not C99. */
static char* copy_line(const char* s) {
    size_t n = strlen(s) + 1;
    char* d = malloc(n);
    if (!d) die("out of memory", NULL);
    return memcpy(d, s, n);
}

static void read_lines(const char* path) {
    FILE* f = fopen(path, "r");
    if (!f) die("cannot read ", path);
    char buf[4096];
    int cap = 0;
    while (fgets(buf, sizeof buf, f)) {
        size_t k = strlen(buf);
        while (k && (buf[k - 1] == '\n' || buf[k - 1] == '\r' || buf[k - 1] == '\f')) buf[--k] = 0;
        for (size_t i = 0; i < k; ++i)
            if (buf[i] == '\f') buf[i] = ' ';
        if (g_n == cap) {
            cap = cap ? cap * 2 : 4096;
            g_lines = realloc(g_lines, cap * sizeof *g_lines);
        }
        g_lines[g_n++] = copy_line(buf);
    }
    fclose(f);
}

/* a page header or footer, or nothing */
static int skip_line(const char* s) {
    const char* t = s;
    while (*t == ' ') ++t;
    if (!*t) return 1;
    if (!strncmp(t, "Copyright", 9) || !strncmp(t, "Proprietary", 11)) return 1;
    if (!strncmp(t, "SST-1 Graphics Engine for 3D Game Acceleration", 46) && t != s) return 1;
    if (!strcmp(t, "Voodoo2 Graphics") && t != s) return 1;
    return 0;
}

/* the columns of S: runs of text separated by two or more spaces */
static int columns(const char* s, char out[][MAXL], int max) {
    int n = 0;
    const char* p = s;
    while (*p == ' ') ++p;
    while (*p && n < max) {
        int k = 0;
        while (*p && !(p[0] == ' ' && (p[1] == ' ' || p[1] == 0))) {
            if (k < MAXL - 1) out[n][k++] = *p;
            ++p;
        }
        out[n][k] = 0;
        ++n;
        while (*p == ' ') ++p;
    }
    return n;
}

static int is_addr(const char* c, unsigned* a) {
    unsigned x, d;
    char close;
    if (sscanf(c, "0x%x(%u%c", &x, &d, &close) == 3 && close == ')' && x == d) {
        *a = x;
        return 1;
    }
    return 0;
}

static int is_bits(const char* c) {
    if (!strcmp(c, "n/a")) return 1;
    int hi, lo, k = 0;
    if (sscanf(c, "%d:%d%n", &hi, &lo, &k) == 2 && c[k] == 0) return 1;
    if (sscanf(c, "%d%n", &hi, &k) == 1 && c[k] == 0) return 1;
    return 0;
}

static void lisp_string(FILE* o, const char* s) {
    fputc('"', o);
    for (; *s; ++s) {
        unsigned char c = (unsigned char)*s;
        if (c == '"' || c == '\\') fputc('\\', o);
        if (c >= 0x80) c = '?'; /* the PDF's typographic quotes and arrows */
        fputc(c, o);
    }
    fputc('"', o);
}

static void squeeze(char* d, const char* s, size_t max) {
    size_t k = 0;
    int sp = 0;
    while (*s == ' ') ++s;
    for (; *s && k + 1 < max; ++s) {
        if (*s == ' ') {
            sp = 1;
            continue;
        }
        if (sp && k) d[k++] = ' ';
        sp = 0;
        if (k + 1 < max) d[k++] = *s;
    }
    d[k] = 0;
}

typedef struct {
    char name[64], bits[16], alt[16], chip[32], rw[16], sync[32], desc[MAXL];
    unsigned addr, end;
} Reg;

static int registers(FILE* o, const char* model) {
    int i = 0, n = 0;
    while (i < g_n && strncmp(g_lines[i], "5. Memory Mapped Register Set", 29)) ++i;
    while (i < g_n && strncmp(g_lines[i], "Register Name", 13) && strncmp(g_lines[i], " Register Name", 14)) ++i;
    if (i >= g_n) die("no register table in section 5", NULL);
    static Reg regs[512];
    Reg* cur = NULL;
    for (++i; i < g_n; ++i) {
        const char* s = g_lines[i];
        if (strstr(s, "When fbiinit3(0)=1")) break;
        if (skip_line(s)) continue;
        char c[10][MAXL];
        int k = columns(s, c, 10);
        unsigned a;
        if (s[0] != ' ' && k >= 3 && is_addr(c[1], &a)) {
            if (n == 512) die("too many registers", NULL);
            cur = &regs[n++];
            memset(cur, 0, sizeof *cur);
            snprintf(cur->name, sizeof cur->name, "%s", c[0]);
            cur->addr = cur->end = a;
            snprintf(cur->bits, sizeof cur->bits, "%s", c[2]);
            if (k > 3) snprintf(cur->chip, sizeof cur->chip, "%s", c[3]);
            if (k > 4) snprintf(cur->rw, sizeof cur->rw, "%s", c[4]);
            if (k > 5) snprintf(cur->sync, sizeof cur->sync, "%s", c[5]);
            if (k > 6) snprintf(cur->desc, sizeof cur->desc, "%s", c[6]);
            continue;
        }
        if (!cur || s[0] != ' ') continue; /* the header's second lines: "/Fifo?", "lined?" */
        for (int j = 0; j < k; ++j) {
            if (!strcmp(c[j], "to") || !strcmp(c[j], "or")) continue;
            if (is_addr(c[j], &a)) {
                cur->end = a;
            } else if (is_bits(c[j]) && !cur->alt[0] && j < 2) {
                snprintf(cur->alt, sizeof cur->alt, "%s", c[j]);
            } else if (!strcmp(c[j], "/Fifo?") || !strcmp(c[j], "/FIFO?") || !strcmp(c[j], "lined?")) {
            } else {
                size_t l = strlen(cur->desc);
                snprintf(cur->desc + l, sizeof cur->desc - l, "%s%s", l ? " " : "", c[j]);
            }
        }
    }
    if (!n) die("an empty register table", NULL);
    fprintf(o, "(vd-register-table %s\n", model);
    fprintf(o, "  ;; (name first-address last-address bits chip r/w sync-or-pipelined/fifo description [other-bits])\n");
    for (int r = 0; r < n; ++r) {
        Reg* g = &regs[r];
        fprintf(o, "  (");
        lisp_string(o, g->name);
        fprintf(o, " #x%03X #x%03X ", g->addr, g->end);
        lisp_string(o, g->bits);
        fputc(' ', o);
        lisp_string(o, g->chip);
        fputc(' ', o);
        lisp_string(o, g->rw);
        fputc(' ', o);
        lisp_string(o, g->sync);
        fputc(' ', o);
        lisp_string(o, g->desc);
        if (g->alt[0]) {
            fputc(' ', o);
            lisp_string(o, g->alt);
        }
        fprintf(o, ")%s\n", r + 1 == n ? ")" : "");
    }
    return n;
}

/* a section header "5.16 fbzColorPath Register": its number and title, else 0 */
static int section(const char* s, char* num, char* title) {
    int k = 0;
    if (s[0] != '5' || s[1] != '.') return 0;
    while (s[k] && (isdigit((unsigned char)s[k]) || s[k] == '.')) ++k;
    if (s[k] != ' ' || k < 3) return 0;
    snprintf(num, 16, "%.*s", k, s);
    squeeze(title, s + k, 120);
    return 1;
}

static int bit_tables(FILE* o, const char* model) {
    int i = 0, tables = 0;
    char num[16] = "", title[128] = "";
    while (i < g_n && strncmp(g_lines[i], "5.1 ", 4)) ++i;
    for (; i < g_n; ++i) {
        const char* s = g_lines[i];
        if (!strncmp(s, "6. PCI Configuration", 20)) break;
        char n2[16], t2[128];
        if (section(s, n2, t2)) {
            /* a subsection (5.18.1) keeps its register's section */
            if (strchr(n2 + 2, '.') == NULL) {
                strcpy(num, n2);
                strcpy(title, t2);
            }
            continue;
        }
        if (strncmp(s, "Bit ", 4) || !strstr(s, "Description")) continue;
        /* the label: the line before, when it names registers rather than says something */
        char label[200] = "";
        for (int j = i - 1; j > 0; --j) {
            if (skip_line(g_lines[j])) continue;
            char sq[200];
            squeeze(sq, g_lines[j], sizeof sq);
            if (!strchr(sq, '.') && !strchr(sq, '(') && strlen(sq) < 120 && g_lines[j][0] != ' ') strcpy(label, sq);
            break;
        }
        fprintf(o, "(vd-bit-table %s ", model);
        lisp_string(o, num);
        fputc(' ', o);
        lisp_string(o, title);
        fputc(' ', o);
        lisp_string(o, label);
        fprintf(o, "\n  (");
        int rows = 0;
        for (++i; i < g_n; ++i) {
            const char* r = g_lines[i];
            if (skip_line(r)) continue;
            if (r[0] == ' ') continue; /* a row's continuation, a group title */
            if (!isdigit((unsigned char)r[0])) {
                --i;
                break;
            }
            int hi, lo, k = 0;
            if (sscanf(r, "%d:%d%n", &hi, &lo, &k) != 2) {
                if (sscanf(r, "%d%n", &hi, &k) != 1) break;
                lo = hi;
            }
            if (r[k] != ' ') {
                --i;
                break;
            }
            char text[80];
            squeeze(text, r + k, 73);
            fprintf(o, "%s(%d %d ", rows ? "\n   " : "", hi, lo);
            lisp_string(o, text);
            fputc(')', o);
            ++rows;
        }
        fprintf(o, "))\n");
        ++tables;
    }
    return tables;
}

int main(int argc, char** argv) {
    const char *text = NULL, *sha = NULL, *model = NULL, *dir = NULL;
    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "--text")) text = argv[i + 1];
        else if (!strcmp(argv[i], "--sha256")) sha = argv[i + 1];
        else if (!strcmp(argv[i], "--model")) model = argv[i + 1];
        else if (!strcmp(argv[i], "-o")) dir = argv[i + 1];
        else die("unknown argument ", argv[i]);
    }
    if (!text || !sha || !model || !dir) die("usage: vdgen --text SPEC.TXT --sha256 HEX --model sst1|voodoo2 -o DIR", NULL);
    const char* doc = NULL;
    if (!strcmp(model, "sst1"))
        doc = "3dfx Interactive, \"SST-1 (a.k.a. Voodoo Graphics) High Performance Graphics Engine for 3D Game\n"
              ";;;; Acceleration\", Revision 1.61, December 1, 1999 [SST1]";
    else if (!strcmp(model, "voodoo2"))
        doc = "3dfx Interactive, \"Voodoo2 Graphics High Performance Graphics Engine for 3D Game\n"
              ";;;; Acceleration\", Revision 1.16, December 1, 1999 [V2SPEC]";
    else
        die("unknown model ", model);
    read_lines(text);
    char path[1024];
    snprintf(path, sizeof path, "%s/%s.lisp", dir, model);
    FILE* o = fopen(path, "w");
    if (!o) die("cannot write ", path);
    fprintf(o, ";;;; %s.lisp - the %s's registers and bit tables, from its specification\n", model, model);
    fprintf(o, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(o, ";;;; GENERATED by tools/vdgen from %s,\n", doc);
    fprintf(o, ";;;; section 5 (\"Memory Mapped Register Set\"), whose PDF's SHA-256 is\n;;;; %s.\n", sha);
    fprintf(o, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target vd-regen.\n\n");
    fprintf(o, "(in-package :isa.voodoo)\n\n");
    int r = registers(o, model);
    fputc('\n', o);
    int t = bit_tables(o, model);
    fclose(o);
    fprintf(stderr, "vdgen: %s: %d registers, %d bit tables\n", model, r, t);
    return 0;
}
