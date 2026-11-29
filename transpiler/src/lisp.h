/* lpc - lisp-ps3 compiler: Common Lisp machine description -> C99.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Compile-time object model. Everything here exists only while lpc runs;
 * nothing of it reaches the emulator binary. Memory is an arena that is
 * never freed (lpc is a short-lived build tool).
 */
#ifndef LPC_LISP_H
#define LPC_LISP_H

#include <setjmp.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

/* ---- 128-bit two's complement integers (portable C99) ---------------- */

typedef struct {
	uint64_t lo;
	int64_t hi;
} i128;

i128 i128_from_i64(int64_t v);
i128 i128_from_u64(uint64_t v);
int i128_sign(i128 a); /* -1, 0, 1 */
int i128_cmp(i128 a, i128 b);
int i128_eq(i128 a, i128 b);
int i128_fits_i64(i128 a);
int i128_fits_u64(i128 a);
int64_t i128_to_i64(i128 a);
i128 i128_neg(i128 a, int *ovf);
i128 i128_add(i128 a, i128 b, int *ovf);
i128 i128_sub(i128 a, i128 b, int *ovf);
i128 i128_mul(i128 a, i128 b, int *ovf);
/* floor = 0: truncate toward zero; floor = 1: toward -inf (CL floor) */
i128 i128_div(i128 a, i128 b, int floor, i128 *rem, int *ovf);
i128 i128_and(i128 a, i128 b);
i128 i128_or(i128 a, i128 b);
i128 i128_xor(i128 a, i128 b);
i128 i128_not(i128 a);
i128 i128_shl(i128 a, int n, int *ovf); /* n in [0, 127] */
i128 i128_sar(i128 a, int n);           /* n >= 0 */
int i128_bit(i128 a, int n);
/* CL integer-length: bits needed excluding sign */
int i128_length(i128 a);
int i128_logcount(i128 a);
/* write in radix 2..36 into buf (>= 132 bytes) */
char *i128_to_str(i128 a, int radix, char *buf);
double i128_to_double(i128 a);

/* ---- objects ---------------------------------------------------------- */

enum kind {
	K_CONS,
	K_SYM,
	K_INT,
	K_FLT,  /* single or double, see u.f.dbl */
	K_STR,
	K_CHR,
	K_PRIM, /* builtin function */
	K_FN,   /* interpreted closure or macro */
	K_VEC,  /* simple-vector */
	K_STRUCT, /* compile-time defstruct instance */
	K_HASH,   /* hash table (eq/eql/equal) */
	K_STREAM  /* string or file stream */
};

typedef struct obj *L;
typedef L (*prim_fn)(L args, L form);

/* symbol flags */
#define SF_SPECIAL 1u  /* defvar / defparameter */
#define SF_CONST 2u    /* defconstant, keywords, nil, t */
#define SF_BOUND 4u
#define SF_FBOUND 8u
#define SF_MACRO 16u   /* fn is a macro function */
#define SF_SPECOP 32u  /* special operator handled by eval */

struct obj {
	unsigned char kind;
	unsigned short file; /* source position of conses made by the reader */
	unsigned line;
	union {
		struct {
			L car, cdr;
		} c;
		struct {
			const char *name;
			L value;
			L fn;
			L plist;
			unsigned flags;
			unsigned id; /* stable order for emission */
		} s;
		i128 i;
		struct {
			double v;
			int dbl;
		} f;
		struct {
			char *p;
			size_t n;
		} str;
		int ch;
		struct {
			const char *name;
			prim_fn fn;
			int min, max; /* max < 0: &rest */
		} prim;
		struct {
			L name;
			L params; /* lambda list */
			L body;
			L env;   /* lexical environment, see eval.c */
			L fenv;  /* lexical function environment */
		} fn;
		struct {
			L *p;
			size_t n;
		} vec;
		struct {
			L type; /* symbol naming the defstruct */
			L *slots;
			size_t n;
		} st;
		struct {
			L *keys, *vals;
			size_t cap, count;
			int test; /* 0 eq, 1 eql, 2 equal, 3 equalp */
		} h;
		struct {
			FILE *f;      /* NULL: string stream */
			char *buf;    /* string stream contents */
			size_t n, cap, pos;
			int input;
		} sm;
	} u;
};

extern L NIL, T;
/* frequently used symbols */
extern L S_QUOTE, S_QUASI, S_UNQUOTE, S_UNQUOTE_SPLICING, S_FUNCTION,
    S_LAMBDA, S_OPTIONAL, S_REST, S_BODY, S_KEY, S_AUX, S_ALLOW_OTHER_KEYS,
    S_WHOLE, S_ENVIRONMENT, S_DECLARE;

/* ---- allocation ---------------------------------------------------------- */

void *lpc_alloc(size_t n);
char *lpc_strdup(const char *s, size_t n);

L cons(L a, L d);
L mk_int(i128 v);
L mk_int64(int64_t v);
L mk_flt(double v, int dbl);
L mk_str(const char *p, size_t n);
L mk_chr(int c);
L mk_vec(size_t n, L init);
L intern(const char *name);          /* name is already in canonical case */
L intern_n(const char *name, size_t n);
L make_symbol(const char *name);     /* uninterned (gensym) */
L mk_prim(const char *name, prim_fn fn, int min, int max);
void defprim(const char *name, prim_fn fn, int min, int max);

#define CAR(x) ((x)->u.c.car)
#define CDR(x) ((x)->u.c.cdr)
#define CONSP(x) ((x)->kind == K_CONS)
#define SYMBOLP(x) ((x)->kind == K_SYM)
#define INTP(x) ((x)->kind == K_INT)
#define STRP(x) ((x)->kind == K_STR)
#define LISTP(x) ((x) == NIL || CONSP(x))

L car(L x);
L cdr(L x);
L nth(int n, L x);
L list1(L a);
L list2(L a, L b);
L list3(L a, L b, L c);
L list4(L a, L b, L c, L d);
int list_length(L x); /* -1 if not a proper list */
L nreverse(L x);
L append2(L a, L b);
int is_keyword(L x);

/* ---- source files & errors ---------------------------------------------- */

int lpc_add_file(const char *path);
const char *lpc_file_name(int id);

extern jmp_buf *lpc_err_jmp;
extern char lpc_err_msg[1024];
/* raise an error with a position taken from form (may be NULL) */
void lpc_error(L form, const char *fmt, ...)
#if defined(__GNUC__)
    __attribute__((noreturn, format(printf, 2, 3)))
#endif
    ;
extern L lpc_cur_form; /* innermost form with a source position */

/* ---- reader / printer --------------------------------------------------- */

typedef struct reader {
	const char *p, *end;
	const char *base;
	int file;
	unsigned line;
} reader;

void reader_init(reader *r, const char *text, size_t n, int file);
/* returns 0 at end of input, 1 with *out set */
int read_form(reader *r, L *out);
/* reads a whole file; returns list of forms */
L read_file(const char *path);
L read_from_string(const char *s, size_t n, size_t *consumed);

/* features for #+ / #- */
void add_feature(const char *kw);

void prin1(FILE *f, L x);
void princ(FILE *f, L x);
/* to an allocated string */
char *print_to_string(L x, int escape);

/* ---- hash tables, equality, streams (builtins.c) ------------------------- */

L mk_hash(int test);
L hash_get(L h, L key, int *found);
void hash_put(L h, L key, L val);
int hash_rem(L h, L key);
int eql(L a, L b);
int equal(L a, L b);
L mk_string_stream(int input, const char *s, size_t n);
void stream_write(L s, const char *p, size_t n);
L stream_string(L s); /* string output stream contents */
void builtins_init(void);
L std_output(void);

/* ---- evaluator ----------------------------------------------------------- */

void eval_init(void);
L eval(L form, L env, L fenv);
L eval_toplevel(L form);
L apply_fn(L fn, L args);
L macroexpand_1(L form, L fenv, int *expanded);
L macroexpand(L form, L fenv);
void load_file(const char *path);
L parse_body(L body, L *decls, L *doc);
L fn_name_sym(L name); /* NAME or (SETF NAME) -> symbol */
L call_values(L list); /* set multiple values, return primary */
extern int mv_set;
extern L mv_list;
L qq_expand_eval(L x, L env, L fenv, int depth);
int truthy(L x);
#define BOOL(c) ((c) ? T : NIL)

/* emission hooks (lower.c) */
void lower_init(void);
void lower_note_toplevel(L form);

#endif
