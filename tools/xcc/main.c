/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * cc: the command line.
 *
 *   xcc [-t TARGET] --tree FILE.c    the tree, a node a line, no handles
 *   xcc [-t TARGET] [--base ADDRESS] --bitcode FILE.c...
 *                                   the bitcode, a word a line, then the data
 *   xcc [-t TARGET] [--base ADDRESS] --lisp [-o OUT] FILE.c...
 *                                   the same words as a Lisp file for the
 *                                   tests of src/isa/cbc; with --image BIN
 *                                   the words go to BIN, which the Lisp file
 *                                   names
 *                                   --frame with either: each object in the
 *                                   frame, none in a register
 *                                   -k with either: every function and object
 *                                   it refuses, and the names no file defines;
 *                                   no words
 *   xcc --targets                    the targets it knows
 *
 * Several files are one program: a name with external linkage in one stands
 * for its definition in another. -D NAME[=VALUE] and -I DIR as a C compiler
 * takes them.
 */
#include <stdlib.h>
#include <string.h>

#include "cc.h"

static const char *const kind_name[CA_NKIND] = {
	"num", "fnum", "charlit", "str", "id", "call", "index", "member",
	"arrow", "postinc", "postdec", "preinc", "predec", "addr", "deref",
	"plus", "neg", "bnot", "lnot", "sizeof-e", "sizeof-t", "cast", "bin",
	"land", "lor", "cond", "assign", "comma", "compound", "init",
	"block", "expr", "if", "while", "do", "for", "return", "break",
	"continue", "goto", "label", "switch", "case", "default", "decl",
	"empty", "func", "gdecl", "typedef", "desig"
};

/* which of a, b, c, d are nodes: one bit each; lists apart */
static unsigned
children(int k)
{
	switch (k) {
	case CA_INDEX: case CA_BIN: case CA_LAND: case CA_LOR: case CA_ASSIGN:
	case CA_COMMA: case CA_WHILE: case CA_DO: case CA_SWITCH:
		return 3;
	case CA_COND: case CA_IF:
		return 7;
	case CA_FOR:
		return 15;
	case CA_NUM: case CA_FNUM: case CA_CHARLIT: case CA_STR: case CA_ID:
	case CA_SIZEOF_T: case CA_BREAK: case CA_CONTINUE: case CA_GOTO:
	case CA_EMPTY: case CA_TYPEDEF: case CA_INIT: case CA_BLOCK:
		return 0;
	}
	return 1;
}

static void
op_text(struct sbuf *b, int64_t op)
{
	static const char *const two[] = {"<<", ">>", "<=", ">=", "==", "!="};

	if (op >= CO_SHL && op <= CO_NE)
		sb_printf(b, " %s", two[op - CO_SHL]);
	else if (op > 32 && op < 127)
		sb_printf(b, " %c", (int)op);
	else if (op)
		sb_printf(b, " op%lld", (long long)op);
}

static void
tree(const struct cf_unit *u, struct sbuf *b, uint32_t n, int depth)
{
	const struct cf_ast *A = &u->A;
	int k = A->kind[n];
	unsigned ch = children(k), i;
	const uint32_t *f[4];

	f[0] = A->a, f[1] = A->b, f[2] = A->c, f[3] = A->d;
	sb_printf(b, "%*s%s", depth * 2, "", kind_name[k]);
	switch (k) {
	case CA_NUM: case CA_CHARLIT: case CA_CASE:
		sb_printf(b, " %lld", (long long)A->iv[n]);
		break;
	case CA_FNUM:
		sb_printf(b, " %a", A->fv[n]);
		break;
	case CA_ID: case CA_DECL: case CA_GDECL: case CA_FUNC: case CA_TYPEDEF:
		sb_printf(b, " %s", sym_str(u->S.name[A->iv[n]]));
		break;
	case CA_GOTO: case CA_LABEL:
		sb_printf(b, " %s", sym_str((uint32_t)A->iv[n]));
		break;
	case CA_MEMBER: case CA_ARROW:
		sb_printf(b, " %s", sym_str(CT.fname[A->iv[n]]));
		break;
	case CA_BIN: case CA_ASSIGN:
		op_text(b, A->iv[n]);
		break;
	case CA_CAST:
		if (A->iv[n])
			sb_puts(b, " implicit");
		break;
	}
	if (k < CA_BLOCK || k == CA_FUNC || k == CA_DECL || k == CA_GDECL ||
	    k == CA_TYPEDEF) {
		uint32_t ty = k < CA_BLOCK || k == CA_FUNC ? A->ty[n] :
		    u->S.ty[A->iv[n]];

		if (ty) {
			sb_puts(b, " : ");
			ct_str(b, ty, "");
		}
	}
	sb_putc(b, '\n');
	for (i = 0; i < 4; i++)
		if (ch & (1u << i)) {
			if (f[i][n])
				tree(u, b, f[i][n], depth + 1);
			else if (ch >> (i + 1))
				sb_printf(b, "%*s-\n", depth * 2 + 2, "");
		}
	if (k == CA_CALL)
		for (i = 0; i < A->c[n]; i++)
			tree(u, b, A->lst[A->b[n] + i], depth + 1);
	if (k == CA_INIT || k == CA_BLOCK)
		for (i = 0; i < A->b[n]; i++)
			tree(u, b, A->lst[A->a[n] + i], depth + 1);
}

static char *
slurp(const char *path)
{
	FILE *fp = fopen(path, "rb");
	struct sbuf b = {0};
	int c;

	if (fp == NULL)
		return NULL;
	while ((c = getc(fp)) != EOF)
		sb_putc(&b, c);
	fclose(fp);
	return (char *)sb_str(&b);
}

/* a C name as a Lisp constant's: +cc-NAME+ */
static void
lisp_name(struct sbuf *b, const char *s)
{
	sb_puts(b, "+cc-");
	for (; *s; s++)
		sb_putc(b, *s == '_' ? '-' : *s);
	sb_putc(b, '+');
}

/* --frame: each object in the frame, none in a register */
static int frame_only;

/* -k: every refusal, no words */
static int keep_going;

/* --image FILE: the words in FILE, 8 bytes each, little-endian; the Lisp
 * file then names FILE instead of holding them */
static const char *image_file;

/* --exe FILE: a program for src/sys/cbc's kit: fourteen words (the magic,
 * the base, the entry __xcc_start, the number of words, the flags, the TLS
 * block's size, the address and size of its initial values, the bytes after
 * the words that start as zeros, the host table's address and its number of
 * entries, the number of code words, the place in the file of the symbol
 * table and its number of entries), then the words, then the symbol table,
 * which is not loaded: for each name that is not static its value, its
 * flags (bit 0 a function), its length, its signature's length (a
 * function's in the host table's letters, 0 for none), then its bytes and
 * the signature's, each to a multiple of 8. With --native and no
 * __xcc_start the entry is 0: an image the host enters through its
 * functions (an ahead-of-time object's thunks).
 * Flags bit 0 (--native): the native memory mode of an ahead-of-time image,
 * C's own, not the bitcode's (mod 2^32), which the machine refuses it for;
 * 0 unless asked */
static const char *exe_file;
static int native_memory;
#define EXE_MAGIC 0x3430455845434243ull	/* "CBCEXE04", little-endian */
#define EXE_HEAD 14
#define EXE_NATIVE_MEMORY 1u

static int
write_exe(const struct cc_image *img)
{
	uint64_t head[EXE_HEAD] = {EXE_MAGIC, img->base, 0, img->nword,
	    native_memory ? EXE_NATIVE_MEMORY : 0, img->tls_size, img->tls_init,
	    img->tls_init_size, img->bss, img->hosts, img->nhosts, img->ncode,
	    8ull * EXE_HEAD + 8ull * img->nword, img->nsym};
	FILE *fp;
	uint32_t i;
	int k, ok;

	for (i = 0; i < img->nsym; i++)
		if (img->sym[i].func && strcmp(img->sym[i].name, "__xcc_start") == 0)
			head[2] = img->sym[i].addr;
	if (head[2] == 0 && !native_memory) {
		fprintf(stderr, "xcc: --exe needs the start __xcc_start (tools/xcc/libc/start.c) among the files, or "
		    "--native for an image the host enters through its functions\n");
		return 0;
	}
	fp = fopen(exe_file, "wb");
	ok = fp != NULL;
	for (i = 0; ok && i < EXE_HEAD; i++)
		for (k = 0; ok && k < 8; k++)
			ok = putc((int)(head[i] >> (8 * k) & 0xFF), fp) != EOF;
	for (i = 0; ok && i < img->nword; i++)
		for (k = 0; ok && k < 8; k++)
			ok = putc((int)(img->word[i] >> (8 * k) & 0xFF), fp) != EOF;
	for (i = 0; ok && i < img->nsym; i++) {
		uint64_t w[4] = {img->sym[i].addr, img->sym[i].func ? 1u : 0u, strlen(img->sym[i].name),
		    strlen(img->sym[i].sig)};
		size_t j;

		for (j = 0; ok && j < 32; j++)
			ok = putc((int)(w[j / 8] >> (8 * (j % 8)) & 0xFF), fp) != EOF;
		for (j = 0; ok && j < (w[2] + 7) / 8 * 8; j++)
			ok = putc(j < w[2] ? (unsigned char)img->sym[i].name[j] : 0, fp) != EOF;
		for (j = 0; ok && j < (w[3] + 7) / 8 * 8; j++)
			ok = putc(j < w[3] ? (unsigned char)img->sym[i].sig[j] : 0, fp) != EOF;
	}
	if (fp == NULL || fclose(fp) == EOF || !ok) {
		fprintf(stderr, "xcc: cannot write %s\n", exe_file);
		return 0;
	}
	return 1;
}

static int
write_image(const struct cc_image *img)
{
	FILE *fp = fopen(image_file, "wb");
	uint32_t i;
	int k, ok = fp != NULL;

	for (i = 0; ok && i < img->nword; i++)
		for (k = 0; ok && k < 8; k++)
			ok = putc((int)(img->word[i] >> (8 * k) & 0xFF), fp) != EOF;
	if (fp == NULL || fclose(fp) == EOF || !ok) {
		fprintf(stderr, "xcc: cannot write %s\n", image_file);
		return 0;
	}
	return 1;
}

static int
code(struct cf_unit **u, uint32_t nu, const struct cc_target *tg, uint64_t base,
    int lisp, const char *to)
{
	const char *file = strrchr(u[0]->path, '/') ? strrchr(u[0]->path, '/') + 1 :
	    u[0]->path;
	struct cc_image img;
	struct sbuf out = {0}, err = {0};
	uint32_t i;

	i = (uint32_t)cc_lower(u, nu, tg, base, &img, lisp || exe_file ? NULL : &out, &err,
	    (frame_only ? 0 : CC_LOWER_REGS) | (keep_going ? CC_LOWER_KEEP_GOING : 0) |
	    (native_memory ? CC_LOWER_HOST : 0));
	if (keep_going || !i) {
		fprintf(stderr, "%s\n", sb_str(&err));
		return !i;
	}
	if (exe_file)
		return write_exe(&img) ? 0 : 1;
	if (lisp && image_file) {
		const char *c;

		if (!write_image(&img))
			return 1;
		/* the path as bytes stored by a macro: no string at run time */
		sb_printf(&out, ";;;; made by xcc --lisp --image from %s: do not edit\n"
		    "(in-package :isa.cbc)\n(defconstant +cc-base+ #x%llX)\n"
		    "(defconstant +cc-words+ %u)\n"
		    "(defmacro cc-store-image-path (at)\n"
		    "  \"the image file's path stored at AT, its bytes -> its length\"\n"
		    "  `(progn\n", file, (unsigned long long)base, img.nword);
		for (c = image_file; *c; c++)
			sb_printf(&out, "     (cbc-store 8 (+ ,at %d) %d)\n", (int)(c - image_file),
			    (unsigned char)*c);
		sb_printf(&out, "     %d))\n", (int)strlen(image_file));
	} else if (lisp) {
		sb_printf(&out, ";;;; made by xcc --lisp from %s: do not edit\n"
		    "(in-package :isa.cbc)\n(defconstant +cc-base+ #x%llX)\n"
		    "(defconstant +cc-words+ %u)\n(defparameter *cc-image*\n"
		    "  (coerce (cbc-assemble\n           '(", file,
		    (unsigned long long)base, img.nword);
		for (i = 0; i < img.nword; i++)
			sb_printf(&out, "%s#x%016llX", i == 0 ? "" : i % 4 ? " " :
			    "\n             ", (unsigned long long)img.word[i]);
		sb_printf(&out, ")\n           +cc-base+)\n          'vector))\n"
		    "(declaim (type (simple-array (unsigned-byte 64) (%u)) *cc-image*))\n",
		    img.nword);
	}
	if (lisp) {
		for (i = 0; i < img.nsym; i++) {
			sb_puts(&out, "(defconstant ");
			lisp_name(&out, img.sym[i].name);
			sb_printf(&out, " #x%llX)\n", (unsigned long long)img.sym[i].addr);
		}
	} else {
		for (i = img.ncode; i < img.nword; i++)
			sb_printf(&out, "%08llx %016llx  data\n", (unsigned long long)
			    (base + 8ull * i), (unsigned long long)img.word[i]);
		for (i = 0; i < img.nsym; i++)
			sb_printf(&out, "%s %s %08llx\n", img.sym[i].func ? "function" :
			    "object", img.sym[i].name, (unsigned long long)img.sym[i].addr);
		if (img.tls_size)
			sb_printf(&out, "thread-local block %u bytes, aligned to %u, its first %u "
			    "from %08llx\n", img.tls_size, img.tls_align, img.tls_init_size,
			    (unsigned long long)img.tls_init);
		if (img.bss)
			sb_printf(&out, "zeroed %llu bytes after the words, from %08llx\n",
			    (unsigned long long)img.bss, (unsigned long long)(base + 8ull * img.nword));
		for (i = 0; i < img.nhosts; i++)
			sb_printf(&out, "host %u %s %s, entry at %08llx\n", i, img.host_name[i], img.host_sig[i],
			    (unsigned long long)(img.hosts + 24ull * i));
	}
	if (to == NULL) {
		fputs(sb_str(&out), stdout);
	} else {
		FILE *fp = fopen(to, "wb");

		if (fp == NULL || fputs(sb_str(&out), fp) == EOF || fclose(fp) == EOF) {
			fprintf(stderr, "xcc: cannot write %s\n", to);
			return 1;
		}
	}
	return 0;
}

static int
usage(void)
{
	fprintf(stderr, "usage: xcc [-t TARGET] [-D NAME[=VALUE]] [-I DIR] --tree FILE.c\n"
	    "       xcc [-t TARGET] [-D NAME[=VALUE]] [-I DIR] [--base ADDRESS] [--frame] [-k]\n"
	    "           --bitcode|--lisp [-o OUT] [--image BIN] FILE.c...\n"
	    "       xcc [-t TARGET] [-D NAME[=VALUE]] [-I DIR] [--native] --exe OUT FILE.c...\n"
	    "       xcc --targets\n");
	return 2;
}

/* -D NAME[=VALUE] as a #define line, VALUE 1 where it is not given */
static void
define(struct sbuf *b, const char *arg)
{
	const char *eq = strchr(arg, '=');

	if (eq)
		sb_printf(b, "#define %.*s %s\n", (int)(eq - arg), arg, eq + 1);
	else
		sb_printf(b, "#define %s 1\n", arg);
}

int
main(int argc, char **argv)
{
	const struct cc_target *tg = cc_target_nth(0);
	const char *to = NULL, **path, **incdir;
	struct cf_unit **u;
	struct sbuf out = {0}, defs = {0};
	uint32_t i, npath = 0, nincdir = 0;
	int a, want_tree = 0, want_code = 0;
	uint64_t base = 0x10000;

	path = xcalloc((size_t)argc, sizeof *path);
	incdir = xcalloc((size_t)argc + 1, sizeof *incdir);
	for (a = 1; a < argc; a++) {
		if (strcmp(argv[a], "--targets") == 0) {
			for (i = 0; cc_target_nth((int)i); i++)
				puts(cc_target_nth((int)i)->name);
			return 0;
		} else if (strcmp(argv[a], "-t") == 0 && a + 1 < argc) {
			tg = cc_target_find(argv[++a]);
			if (tg == NULL) {
				fprintf(stderr, "xcc: no target %s\n", argv[a]);
				return 2;
			}
		} else if (strcmp(argv[a], "--tree") == 0) {
			want_tree = 1;
		} else if (strcmp(argv[a], "--bitcode") == 0) {
			want_code = 1;
		} else if (strcmp(argv[a], "--frame") == 0) {
			frame_only = 1;
		} else if (strcmp(argv[a], "-k") == 0) {
			keep_going = 1;
		} else if (strcmp(argv[a], "--lisp") == 0) {
			want_code = 2;
		} else if (strcmp(argv[a], "--image") == 0 && a + 1 < argc) {
			image_file = argv[++a];
		} else if (strcmp(argv[a], "--exe") == 0 && a + 1 < argc) {
			exe_file = argv[++a];
			if (!want_code)
				want_code = 1;
		} else if (strcmp(argv[a], "--native") == 0) {
			native_memory = 1;
		} else if (strcmp(argv[a], "-o") == 0 && a + 1 < argc) {
			to = argv[++a];
		} else if (strcmp(argv[a], "--base") == 0 && a + 1 < argc) {
			base = strtoull(argv[++a], NULL, 0);
		} else if (strcmp(argv[a], "-D") == 0 && a + 1 < argc) {
			define(&defs, argv[++a]);
		} else if (strncmp(argv[a], "-D", 2) == 0 && argv[a][2]) {
			define(&defs, argv[a] + 2);
		} else if (strcmp(argv[a], "-I") == 0 && a + 1 < argc) {
			incdir[nincdir++] = argv[++a];
		} else if (strncmp(argv[a], "-I", 2) == 0 && argv[a][2]) {
			incdir[nincdir++] = argv[a] + 2;
		} else if (argv[a][0] != '-') {
			path[npath++] = argv[a];
		} else {
			fprintf(stderr, "xcc: no option %s\n", argv[a]);
			return usage();
		}
	}
	if (npath == 0 || (!want_tree && !want_code) || (want_tree && npath > 1))
		return usage();
	/* --native lowers calls of the host (hcall) and marks an --exe image:
	 * --bitcode lists what it makes, the other outputs have no place for it */
	if (native_memory && !exe_file && !(want_code == 1 && !image_file)) {
		fprintf(stderr, "xcc: --native marks an --exe program or a --bitcode listing, and was given with "
		    "neither\n");
		return usage();
	}
	if (exe_file && (want_tree || want_code == 2 || image_file || to)) {
		fprintf(stderr, "xcc: --exe %s is the program, and was given with %s\n", exe_file,
		    want_tree ? "--tree" : want_code == 2 ? "--lisp" : image_file ? "--image" : "-o");
		return usage();
	}
	cf_pp_incdirs = incdir;
	cf_pp_defines = defs.n ? sb_str(&defs) : NULL;
	u = xcalloc(npath, sizeof *u);
	for (i = 0; i < npath; i++) {
		char *text = slurp(path[i]);

		if (text == NULL) {
			fprintf(stderr, "xcc: cannot read %s\n", path[i]);
			return 1;
		}
		u[i] = xcalloc(1, sizeof *u[i]);
		if (!cf_preprocess(u[i], path[i], text, tg) || !cf_parse(u[i])) {
			fprintf(stderr, "%s\n", sb_str(&u[i]->err));
			return 1;
		}
	}
	if (want_code)
		return code(u, npath, tg, base, want_code == 2, to);
	/* not what the built-in headers declare */
	for (i = 0; i < u[0]->A.d[0]; i++) {
		uint32_t n = u[0]->A.lst[u[0]->top + i];

		if (!(u[0]->tk.fl[u[0]->A.t0[n]] & CTF_BUILTIN))
			tree(u[0], &out, n, 0);
	}
	fputs(sb_str(&out), stdout);
	return 0;
}
