/* SPDX-License-Identifier: GPL-3.0-or-later */
/* gcdspgen: the GameCube DSP's encodings from Duddie's "GameCube DSP User's Manual".
     gcdspgen --tex MANUAL.TEX --sha256 HEX --version TEXT -o OPCODES.LISP
   MANUAL.TEX is the manual's LaTeX source (Dolphin's docs/DSP/GameCube_DSP_Users_Manual, GFDL-1.2-or-later). Only
   facts are read from it, never its prose or its Operation text (the manual's licence is not one xspe's code may
   take): each opcode's bit pattern (DSPOpcodeBytefield), its assembler syntax (DSPOpcodeFormat) and the flags it
   writes (DSPOpcodeFlags). OPCODES.LISP receives one form per opcode:
     (defgcdspenc add "0100 110 d:1 ext:8" :ext 8 :syntax "ADD $acD, $ac(1-D)" :flags "X-XXXXXX")
     (defgcdspenc addi "0000 001 d:1 0000 0000" :word2 i :syntax "ADDI $acD, #I" :flags "X-XXXXXX")
     (defgcdspext l "01 d:3 0 s:2" :syntax "'L $(0x18+D), @$arS")
   The first word is in definsn's notation (MSB first, name:width a field); a second word of 16 bits is one field,
   named by :word2. :ext is the width of the extension opcode a main opcode carries in its low bits (8, or 7 for the
   opcodes whose first nybble is 3), absent when it carries none. An extended opcode is the low byte. Each letter
   of the manual's patterns is a field: d s r i a m keep their letter, t is tt and c is cc (t is Lisp's truth), x
   is the extension (ext), and - a bit that is not decoded. A pattern this reader does not understand (a letter in
   two places, a second word of mixed letters, a width that is not 16 or 32) stops it, naming the opcode. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char* g_text;
static int g_nmain, g_next;

static void fail(const char* op, const char* what, const char* value) {
    fprintf(stderr, "gcdspgen: opcode %s: %s: %s\n", op, what, value);
    exit(1);
}

static char* read_all(const char* path) {
    FILE* f = fopen(path, "rb");
    long n;
    char* s;
    if (!f) return perror(path), exit(1), NULL;
    fseek(f, 0, SEEK_END);
    n = ftell(f);
    fseek(f, 0, SEEK_SET);
    s = (char*)malloc((size_t)n + 1);
    if (!s || fread(s, 1, (size_t)n, f) != (size_t)n) return fprintf(stderr, "gcdspgen: cannot read %s\n", path), exit(1), NULL;
    s[n] = 0;
    fclose(f);
    return s;
}

/* the text of environment ENV inside [p, end): its body between \begin{ENV}...\n and \end{ENV}, or NULL */
static int env_body(const char* p, const char* end, const char* env, const char** b, const char** e) {
    char open[64], close[64];
    const char *s, *t;
    snprintf(open, sizeof open, "\\begin{%s}", env);
    snprintf(close, sizeof close, "\\end{%s}", env);
    s = strstr(p, open);
    if (!s || s >= end) return 0;
    s += strlen(open);
    t = strstr(s, close);
    if (!t || t > end) return 0;
    *b = s, *e = t;
    return 1;
}

/* the field name of a pattern letter */
static const char* field_name(char c) {
    switch (c) {
    case 'd': return "d";
    case 's': return "s";
    case 'r': return "r";
    case 'i': return "i";
    case 'a': return "a";
    case 'm': return "m";
    case 't': return "tt";
    case 'c': return "cc";
    case 'x': return "ext";
    default: return NULL;
    }
}

/* PAT (W bits, MSB first) in definsn's notation into OUT; the width of its run of x into *EXTW */
static void notation(const char* op, const char* pat, int w, char* out, size_t cap, int* extw) {
    int i = 0, n = 0;
    char seen[16] = "";
    out[0] = 0;
    *extw = 0;
    while (i < w) {
        char c = pat[i];
        if (c == '0' || c == '1' || c == '-') {
            int j = i;
            while (j < w && (pat[j] == '0' || pat[j] == '1' || pat[j] == '-')) ++j;
            n += snprintf(out + n, cap - (size_t)n, "%s", n ? " " : "");
            for (; i < j; ++i) out[n++] = pat[i] == '-' ? '.' : pat[i];
            out[n] = 0;
        } else {
            const char* name = field_name(c);
            int j = i;
            char cs[2] = {c, 0};
            if (!name) fail(op, "a character no pattern letter is", cs);
            if (strchr(seen, c)) fail(op, "a letter in two places of its pattern", cs);
            strncat(seen, cs, sizeof seen - strlen(seen) - 1);
            while (j < w && pat[j] == c) ++j;
            if (c == 'x') *extw = j - i;
            n += snprintf(out + n, cap - (size_t)n, "%s%s:%d", n ? " " : "", name, j - i);
            i = j;
        }
    }
}

static void put_string(FILE* o, const char* s) {
    fputc('"', o);
    for (; *s; ++s) {
        if (*s == '"' || *s == '\\') fputc('\\', o);
        fputc(*s, o);
    }
    fputc('"', o);
}

/* one \begin{DSPOpcode}{NAME} ... \end{DSPOpcode} */
static void opcode(FILE* o, const char* name, const char* b, const char* e) {
    const char *fb, *fe, *p;
    char pat[40] = "", lname[32], syntax[160], flags[9] = "", enc[160], word2[8] = "";
    int np = 0, w, i, extw = 0, ext_op = name[0] == '\'';
    size_t k;
    if (!env_body(b, e, "DSPOpcodeBytefield", &fb, &fe)) fail(name, "no DSPOpcodeBytefield", "");
    w = atoi(fb + 1);
    for (p = fb; (p = strstr(p, "\\monobitbox{")) && p < fe;) {
        const char* q = strchr(p, '}');
        const char* v = q + 2;
        p = strchr(v, '}');
        while (v < p && np < 32) {
            if (*v != ' ') pat[np++] = *v;
            ++v;
        }
    }
    pat[np] = 0;
    if (np != 16 && np != 32) fail(name, "a pattern of neither 16 nor 32 bits", pat);
    (void)w;
    if (!env_body(b, e, "DSPOpcodeFormat", &fb, &fe)) fail(name, "no DSPOpcodeFormat", "");
    while (fb < fe && isspace((unsigned char)*fb)) ++fb;
    while (fe > fb && isspace((unsigned char)fe[-1])) --fe;
    k = 0;
    for (p = fb; p < fe && k + 1 < sizeof syntax; ++p) {
        if (*p == '\n') fail(name, "a format of more than one line", "");
        syntax[k++] = *p;
    }
    syntax[k] = 0;
    /* the flags: OS LZ TB S32 S AZ O C, as the manual's table orders them */
    p = strstr(b, "\\DSPOpcodeFlags{");
    if (p && p < e) {
        for (i = 0, p += 15; i < 8; ++i, p += 3) {
            if (p[0] != '{' || p[2] != '}') fail(name, "a flags table of other than eight one-letter cells", p);
            flags[i] = p[1];
        }
        flags[8] = 0;
    } else if ((p = strstr(b, "\\DSPOpcodeFlagsUnchanged")) && p < e)
        strcpy(flags, "--------");
    for (k = 0; name[k + ext_op] && k + 1 < sizeof lname; ++k) lname[k] = (char)tolower((unsigned char)name[k + ext_op]);
    lname[k] = 0;
    if (ext_op) {
        for (i = 0; i < 8; ++i)
            if (pat[i] != 'x') fail(name, "an extended opcode whose high byte is not the main opcode's (xxxx xxxx)", pat);
        if (np != 16) fail(name, "an extended opcode of two words", pat);
        for (i = 8; i < 16; ++i)
            if (pat[i] == 'x') pat[i] = '-';
        notation(name, pat + 8, 8, enc, sizeof enc, &extw);
        fprintf(o, "(defgcdspext %s \"%s\" :syntax ", lname, enc);
        put_string(o, syntax);
        fprintf(o, ")\n");
        ++g_next;
        return;
    }
    if (np == 32) {
        char c = pat[16];
        for (i = 16; i < 32; ++i)
            if (pat[i] != c) fail(name, "a second word of more than one field", pat + 16);
        if (!field_name(c) || c == 'x') fail(name, "a second word that is no field", pat + 16);
        snprintf(word2, sizeof word2, "%s", field_name(c));
        for (i = 0; i < 16; ++i)
            if (pat[i] == c) fail(name, "a second word whose field is also in the first", pat);
    }
    notation(name, pat, 16, enc, sizeof enc, &extw);
    if (extw != 0 && extw != 7 && extw != 8) fail(name, "an extension of other than 7 or 8 bits", pat);
    if (extw && (pat[15] != 'x' || pat[16 - extw] != 'x' || (extw == 7 && pat[8] != '0' && pat[8] != '1')))
        fail(name, "an extension not in the low bits", pat);
    if (!flags[0]) fail(name, "no flags table", "");
    fprintf(o, "(defgcdspenc %s \"%s\"", lname, enc);
    if (extw) fprintf(o, " :ext %d", extw);
    if (word2[0]) fprintf(o, " :word2 %s", word2);
    fprintf(o, " :syntax ");
    put_string(o, syntax);
    fprintf(o, " :flags \"%s\")\n", flags);
    ++g_nmain;
}

int main(int argc, char** argv) {
    const char *tex = NULL, *sha = NULL, *version = NULL, *out = NULL, *p;
    FILE* o;
    int i;
    for (i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--tex") && i + 1 < argc) tex = argv[++i];
        else if (!strcmp(argv[i], "--sha256") && i + 1 < argc) sha = argv[++i];
        else if (!strcmp(argv[i], "--version") && i + 1 < argc) version = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc) out = argv[++i];
        else {
            fprintf(stderr, "gcdspgen: an argument it does not take: %s\n", argv[i]);
            return 2;
        }
    }
    if (!tex || !sha || !version || !out) {
        fprintf(stderr, "usage: gcdspgen --tex MANUAL.TEX --sha256 HEX --version TEXT -o OPCODES.LISP\n");
        return 2;
    }
    g_text = read_all(tex);
    o = fopen(out, "w");
    if (!o) return perror(out), 1;
    fprintf(o, ";;;; opcodes.lisp - the GameCube DSP's encodings (generated, do not edit).\n");
    fprintf(o, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
    fprintf(o, ";;;; GENERATED by tools/gcdspgen (gcdspgen) from Duddie's \"GameCube DSP User's Manual\" [GCDSPUM],\n");
    fprintf(o, ";;;; %s,\n", version);
    fprintf(o, ";;;; whose LaTeX source's SHA-256 is %s.\n", sha);
    fprintf(o, ";;;; Facts only: each opcode's bit pattern, assembler syntax and the flags it writes (OS LZ TB S32\n");
    fprintf(o, ";;;; S AZ O C: - kept, 0 cleared, X written); the semantics are written by hand (src/isa/gcdsp).\n");
    fprintf(o, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target gcdsp-regen.\n\n(in-package :isa.gcdsp)\n\n");
    for (p = g_text; (p = strstr(p, "\\begin{DSPOpcode}{"));) {
        char name[32];
        const char* q = p + 18;
        const char* end = strstr(q, "\\end{DSPOpcode}");
        size_t k = 0;
        while (*q && *q != '}' && k + 1 < sizeof name) name[k++] = *q++;
        name[k] = 0;
        if (!end) fail(name, "no \\end{DSPOpcode}", "");
        opcode(o, name, q, end);
        p = end;
    }
    fprintf(o, "\n;;; %d opcodes, %d extended opcodes\n", g_nmain, g_next);
    fclose(o);
    if (!g_nmain || !g_next) {
        fprintf(stderr, "gcdspgen: %s gives %d opcodes and %d extended opcodes: not the manual's LaTeX source\n", tex,
                g_nmain, g_next);
        return 1;
    }
    fprintf(stderr, "gcdspgen: %d opcodes, %d extended opcodes\n", g_nmain, g_next);
    return 0;
}
