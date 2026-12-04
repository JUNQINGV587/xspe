/* SPDX-License-Identifier: GPL-3.0-or-later */
/* vnidgen: the PS Vita's system functions by NID for xspe, src/sys/vita/gen/nid.lisp, generated from the .hook
   specs of ScarletNX's src/vita/hle/ ([SCARLETNX] in docs/refs.md) and committed: a build reads the committed file,
   and only -DXSPE_REGEN=ON with XSPE_SCARLETNX_DIR makes it again (cmake/vita.cmake: the target vita_nid_gen, the
   test vita_nid_regen). A spec's lines, in the language of ScarletNX's tools/hookgen --vita:

     # a comment
     family kernel
     [0x2dcc4afa] hook sceKernelLoadStartModule(addr address, u32 args, ...) -> u32 = vita_kernel_load_start_module

   The types are u32, i32, u64, i64, f32, f64 and addr (a 4-byte guest address); "..." ends a variadic function's
   arguments. Each argument's place is laid out here, by the procedure call standard for the Arm architecture
   [AAPCS32] 6.1.2 (the VFP variant, 6.5: core registers r0-r3, a 64-bit value in an even pair or 8-aligned on the
   stack, f32 and f64 in s0-s15 and d0-d7 with back-filling, the rest on the stack). A variadic function uses the base
   standard (5.5: floats in core registers) for all of its arguments and its result.

   It writes one Lisp file (src/sys/vita/hle/hledef.lisp reads it), a DEFVNID form for each function, sorted by NID:

     (defvnid #x2DCC4AFA "sceKernelLoadStartModule" "kernel" :u32 (:r 0)
       (("address" :addr (:r 0)) ("args" :u32 (:r 1)) ...) :variadic nil)

   a place being (:r N), (:rr N) (rN and rN+1, low first), (:s N), (:d N) or (:stack OFFSET) (bytes above the stack
   pointer at the call).

   Usage: vnidgen --out OUT.lisp SPEC...
   The output is only rewritten when it changes. Two declarations of one NID are refused. */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_FUNCS 4096
#define MAX_ARGS  32
#define MAX_NAME  80

enum { T_U32, T_I32, T_U64, T_I64, T_F32, T_F64, T_ADDR, T_COUNT };
static const char* const type_names[T_COUNT] = {"u32", "i32", "u64", "i64", "f32", "f64", "addr"};

enum { P_R, P_RR, P_S, P_D, P_STACK };
typedef struct {
    int kind, n;
} Place;
typedef struct {
    int type;
    char name[MAX_NAME];
    Place place;
} Arg;
typedef struct {
    unsigned long nid;
    char name[MAX_NAME], family[MAX_NAME], file[256];
    int ret, nargs, variadic, line;
    Place ret_place;
    Arg args[MAX_ARGS];
} Func;

static Func funcs[MAX_FUNCS];
static int nfuncs;
static const char* cur_file;
static int cur_line;

static void fail(const char* fmt, ...) {
    va_list ap;
    fprintf(stderr, "vnidgen: %s:%d: ", cur_file ? cur_file : "-", cur_line);
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    exit(1);
}

static const char* skip(const char* p) {
    while (*p == ' ' || *p == '\t') p++;
    return p;
}
/* an identifier at p into out -> past it */
static const char* ident(const char* p, char* out) {
    int n = 0;
    p = skip(p);
    while (isalnum((unsigned char)*p) || *p == '_') {
        if (n + 1 >= MAX_NAME) fail("a name too long");
        out[n++] = *p++;
    }
    out[n] = 0;
    if (!n) fail("expected a name at \"%.20s\"", p);
    return p;
}
static int type_of(const char* s) {
    int i;
    for (i = 0; i < T_COUNT; i++)
        if (!strcmp(s, type_names[i])) return i;
    fail("unknown type \"%s\"", s);
    return 0;
}
static int wide(int t) { return t == T_U64 || t == T_I64 || t == T_F64; }
static int floating(int t) { return t == T_F32 || t == T_F64; }

/* [AAPCS32] 6.1.2's allocation: NCRN the next core register, NSAA the next stacked argument's offset, the VFP's
   single-precision registers free (back-filling: a single may take the free half of a pair a double skipped) */
static void layout(Func* f) {
    int ncrn = 0, nsaa = 0, i, vfp_on_stack = 0;
    int s_free[16];
    for (i = 0; i < 16; i++) s_free[i] = 1;
    for (i = 0; i < f->nargs; i++) {
        Arg* a = &f->args[i];
        int t = a->type;
        if (floating(t) && !f->variadic && !vfp_on_stack) {
            int k, found = -1;
            if (t == T_F32) {
                for (k = 0; k < 16 && found < 0; k++)
                    if (s_free[k]) found = k;
                if (found >= 0) {
                    s_free[found] = 0;
                    a->place.kind = P_S, a->place.n = found;
                    continue;
                }
            } else {
                for (k = 0; k < 16 && found < 0; k += 2)
                    if (s_free[k] && s_free[k + 1]) found = k;
                if (found >= 0) {
                    s_free[found] = s_free[found + 1] = 0;
                    a->place.kind = P_D, a->place.n = found / 2;
                    continue;
                }
            }
            /* C.2: no register left: every VFP register is taken, and it goes on the stack */
            for (k = 0; k < 16; k++) s_free[k] = 0;
            vfp_on_stack = 1;
            if (wide(t)) nsaa = (nsaa + 7) & ~7;
            a->place.kind = P_STACK, a->place.n = nsaa;
            nsaa += wide(t) ? 8 : 4;
            continue;
        }
        if (floating(t) && !f->variadic) {
            if (wide(t)) nsaa = (nsaa + 7) & ~7;
            a->place.kind = P_STACK, a->place.n = nsaa;
            nsaa += wide(t) ? 8 : 4;
            continue;
        }
        if (wide(t)) {
            /* C.3: an 8-byte value starts at an even register; C.4: in the core registers when it fits */
            ncrn = (ncrn + 1) & ~1;
            if (ncrn + 2 <= 4) {
                a->place.kind = P_RR, a->place.n = ncrn;
                ncrn += 2;
            } else {
                ncrn = 4;
                nsaa = (nsaa + 7) & ~7;
                a->place.kind = P_STACK, a->place.n = nsaa;
                nsaa += 8;
            }
        } else if (ncrn < 4) {
            a->place.kind = P_R, a->place.n = ncrn++;
        } else {
            a->place.kind = P_STACK, a->place.n = nsaa;
            nsaa += 4;
        }
    }
    /* the result: r0 (r0 and r1 for 64 bits), s0 or d0 in the VFP variant */
    if (floating(f->ret) && !f->variadic)
        f->ret_place.kind = f->ret == T_F32 ? P_S : P_D, f->ret_place.n = 0;
    else
        f->ret_place.kind = wide(f->ret) ? P_RR : P_R, f->ret_place.n = 0;
}

static void parse_hook(const char* p, const char* family) {
    Func* f;
    char word[MAX_NAME], tname[MAX_NAME];
    char* end;
    unsigned long nid;
    int i;
    p = skip(p + 1);
    nid = strtoul(p, &end, 16);
    if (end == p || *end != ']') fail("expected [0xNID]");
    p = ident(end + 1, word);
    if (strcmp(word, "hook")) fail("expected hook after the NID");
    if (nfuncs == MAX_FUNCS) fail("more than %d functions", MAX_FUNCS);
    for (i = 0; i < nfuncs; i++)
        if (funcs[i].nid == nid) fail("NID 0x%08lx declared twice (%s:%d)", nid, funcs[i].file, funcs[i].line);
    f = &funcs[nfuncs++];
    memset(f, 0, sizeof *f);
    f->nid = nid, f->line = cur_line;
    snprintf(f->file, sizeof f->file, "%s", cur_file);
    snprintf(f->family, sizeof f->family, "%s", family);
    p = ident(p, f->name);
    p = skip(p);
    if (*p++ != '(') fail("expected ( after %s", f->name);
    p = skip(p);
    while (*p != ')') {
        if (!strncmp(p, "...", 3)) {
            f->variadic = 1;
            p = skip(p + 3);
            if (*p != ')') fail("... ends the arguments");
            break;
        }
        if (f->nargs == MAX_ARGS) fail("more than %d arguments", MAX_ARGS);
        p = ident(p, tname);
        f->args[f->nargs].type = type_of(tname);
        p = ident(p, f->args[f->nargs].name);
        f->nargs++;
        p = skip(p);
        if (*p == ',') p = skip(p + 1);
        else if (*p != ')') fail("expected , or ) in %s's arguments", f->name);
    }
    p = skip(p + 1);
    if (strncmp(p, "->", 2)) fail("expected -> after %s's arguments", f->name);
    p = ident(p + 2, tname);
    f->ret = type_of(tname);
    p = skip(p);
    if (*p != '=') fail("expected = and a handler after %s's result", f->name);
    layout(f);
}

static void read_spec(const char* path) {
    char line[2048], family[MAX_NAME] = "";
    FILE* in = fopen(path, "r");
    if (!in) {
        fprintf(stderr, "vnidgen: cannot read %s\n", path);
        exit(1);
    }
    cur_file = path, cur_line = 0;
    while (fgets(line, sizeof line, in)) {
        const char* p = skip(line);
        cur_line++;
        if (*p == '#' || *p == '\n' || *p == '\r' || !*p) continue;
        if (!strncmp(p, "family", 6) && isspace((unsigned char)p[6])) {
            ident(p + 6, family);
            continue;
        }
        if (*p == '[') {
            parse_hook(p, family);
            continue;
        }
        fail("expected a family, a [NID] hook or a comment");
    }
    fclose(in);
}

static int by_nid(const void* a, const void* b) {
    unsigned long x = ((const Func*)a)->nid, y = ((const Func*)b)->nid;
    return x < y ? -1 : x > y;
}

static char* obuf;
static size_t olen, ocap;
static void out(const char* fmt, ...) {
    va_list ap;
    int n;
    for (;;) {
        va_start(ap, fmt);
        n = vsnprintf(obuf ? obuf + olen : NULL, obuf ? ocap - olen : 0, fmt, ap);
        va_end(ap);
        if (n < 0) exit(1);
        if (obuf && olen + (size_t)n < ocap) break;
        ocap = (ocap + (size_t)n + 1) * 2;
        obuf = realloc(obuf, ocap);
        if (!obuf) exit(1);
    }
    olen += (size_t)n;
}
static void place(Place p) {
    static const char* const kinds[] = {":r", ":rr", ":s", ":d", ":stack"};
    out("(%s %d)", kinds[p.kind], p.n);
}

static void write_lisp(const char* path) {
    int i, j;
    FILE* f;
    out(";;;; nid.lisp - the PS Vita's system functions by NID, with their arguments' places (AAPCS32).\n"
        ";;;; Generated by tools/vnidgen from ScarletNX's src/vita/hle/*.hook: do not edit. Committed; made again\n"
        ";;;; only with -DXSPE_REGEN=ON and XSPE_SCARLETNX_DIR (the target vita_nid_gen, the test vita_nid_regen,\n"
        ";;;; cmake/vita.cmake).\n\n"
        "(in-package :sys.vita)\n\n");
    for (i = 0; i < nfuncs; i++) {
        const Func* fn = &funcs[i];
        out("(defvnid #x%08lX \"%s\" \"%s\" :%s ", fn->nid, fn->name, fn->family, type_names[fn->ret]);
        place(fn->ret_place);
        out("\n  (");
        for (j = 0; j < fn->nargs; j++) {
            out("%s(\"%s\" :%s ", j ? " " : "", fn->args[j].name, type_names[fn->args[j].type]);
            place(fn->args[j].place);
            out(")");
        }
        out(") :variadic %s)\n", fn->variadic ? "t" : "nil");
    }
    out("\n(defconstant +vnid-count+ %d)\n", nfuncs);
    /* only rewritten when it changes */
    f = fopen(path, "rb");
    if (f) {
        char* old = malloc(olen + 1);
        size_t n = old ? fread(old, 1, olen + 1, f) : 0;
        int same = old && n == olen && !memcmp(old, obuf, olen);
        free(old);
        fclose(f);
        if (same) return;
    }
    f = fopen(path, "wb");
    if (!f || fwrite(obuf, 1, olen, f) != olen || fclose(f)) {
        fprintf(stderr, "vnidgen: cannot write %s\n", path);
        exit(1);
    }
}

int main(int argc, char** argv) {
    const char* out_path = NULL;
    int i, specs = 0;
    for (i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--out") && i + 1 < argc)
            out_path = argv[++i];
        else if (argv[i][0] == '-')
            out_path = NULL, i = argc;
        else
            read_spec(argv[i]), specs++;
    }
    if (!out_path || !specs) {
        fprintf(stderr, "usage: vnidgen --out OUT.lisp SPEC...\n");
        return 2;
    }
    cur_file = NULL;
    qsort(funcs, (size_t)nfuncs, sizeof *funcs, by_nid);
    write_lisp(out_path);
    free(obuf);
    return 0;
}
