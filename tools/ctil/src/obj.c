/* Objects, allocation, symbols, lists, errors.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "lisp.h"

#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

/* ---- arena ---------------------------------------------------------------- */

static char *arena_p, *arena_end;

void *ctil_alloc(size_t n)
{
	void *r;
	n = (n + 15) & ~(size_t)15;
	if ((size_t)(arena_end - arena_p) < n) {
		size_t sz = n > (1u << 22) ? n : (1u << 22);
		arena_p = malloc(sz);
		if (!arena_p) {
			fputs("ctil: out of memory\n", stderr);
			exit(2);
		}
		arena_end = arena_p + sz;
	}
	r = arena_p;
	arena_p += n;
	return r;
}

char *ctil_strdup(const char *s, size_t n)
{
	char *r = ctil_alloc(n + 1);
	memcpy(r, s, n);
	r[n] = 0;
	return r;
}

static L new_obj(int kind)
{
	L o = ctil_alloc(sizeof *o);
	memset(o, 0, sizeof *o);
	o->kind = (unsigned char)kind;
	return o;
}

L NIL, T;
L S_QUOTE, S_QUASI, S_UNQUOTE, S_UNQUOTE_SPLICING, S_FUNCTION, S_LAMBDA,
    S_OPTIONAL, S_REST, S_BODY, S_KEY, S_AUX, S_ALLOW_OTHER_KEYS, S_WHOLE,
    S_ENVIRONMENT, S_DECLARE;

L cons(L a, L d)
{
	L o = new_obj(K_CONS);
	o->u.c.car = a;
	o->u.c.cdr = d;
	if (ctil_cur_form) {
		o->file = ctil_cur_form->file;
		o->line = ctil_cur_form->line;
	}
	return o;
}

L mk_int(iv v)
{
	L o = new_obj(K_INT);
	o->u.i = v;
	return o;
}

L mk_int64(int64_t v) { return mk_int(iv_from_i64(v)); }

L mk_flt(double v, int dbl)
{
	L o = new_obj(K_FLT);
	o->u.f.v = v;
	o->u.f.dbl = dbl;
	return o;
}

L mk_str(const char *p, size_t n)
{
	L o = new_obj(K_STR);
	o->u.str.p = ctil_strdup(p, n);
	o->u.str.n = n;
	return o;
}

L mk_chr(int c)
{
	L o = new_obj(K_CHR);
	o->u.ch = c;
	return o;
}

L mk_vec(size_t n, L init)
{
	L o = new_obj(K_VEC);
	size_t i;
	o->u.vec.p = ctil_alloc((n ? n : 1) * sizeof(L));
	o->u.vec.n = n;
	for (i = 0; i < n; i++)
		o->u.vec.p[i] = init;
	return o;
}

/* ---- symbols -------------------------------------------------------------- */

static L *symtab;
static size_t symtab_cap, sym_interned;
static unsigned sym_count; /* every symbol, interned or not: stable ids */

static unsigned hash_name(const char *s, size_t n)
{
	unsigned h = 2166136261u;
	size_t i;
	for (i = 0; i < n; i++)
		h = (h ^ (unsigned char)s[i]) * 16777619u;
	return h;
}

static L new_symbol(const char *name)
{
	L s = new_obj(K_SYM);
	s->u.s.name = name;
	s->u.s.value = NULL;
	s->u.s.fn = NULL;
	s->u.s.plist = NIL ? NIL : s;
	s->u.s.id = sym_count++;
	return s;
}

static void symtab_grow(void)
{
	L *old = symtab;
	size_t oldcap = symtab_cap, i;
	symtab_cap = symtab_cap ? symtab_cap * 2 : 16384;
	symtab = calloc(symtab_cap, sizeof(L));
	if (!symtab) {
		fputs("ctil: out of memory\n", stderr);
		exit(2);
	}
	for (i = 0; i < oldcap; i++)
		if (old[i]) {
			const char *nm = old[i]->u.s.name;
			size_t j = hash_name(nm, strlen(nm)) & (symtab_cap - 1);
			while (symtab[j])
				j = (j + 1) & (symtab_cap - 1);
			symtab[j] = old[i];
		}
	free(old);
}

L intern_n(const char *name, size_t n)
{
	size_t mask, i;
	if ((sym_interned + 1) * 2 > symtab_cap)
		symtab_grow();
	mask = symtab_cap - 1;
	i = hash_name(name, n) & mask;
	for (;;) {
		L s = symtab[i];
		if (!s)
			break;
		if (strlen(s->u.s.name) == n && memcmp(s->u.s.name, name, n) == 0)
			return s;
		i = (i + 1) & mask;
	}
	symtab[i] = new_symbol(ctil_strdup(name, n));
	sym_interned++;
	if (name[0] == ':') {
		symtab[i]->u.s.value = symtab[i];
		symtab[i]->u.s.flags |= SF_CONST | SF_BOUND;
	}
	return symtab[i];
}

L intern(const char *name) { return intern_n(name, strlen(name)); }

L make_symbol(const char *name)
{
	L s = new_symbol(ctil_strdup(name, strlen(name)));
	s->u.s.plist = NIL;
	return s;
}

int is_keyword(L x) { return x->kind == K_SYM && x->u.s.name[0] == ':'; }

L mk_prim(const char *name, prim_fn fn, int min, int max)
{
	L o = new_obj(K_PRIM);
	o->u.prim.name = name;
	o->u.prim.fn = fn;
	o->u.prim.min = min;
	o->u.prim.max = max;
	return o;
}

void defprim(const char *name, prim_fn fn, int min, int max)
{
	L s = intern(name);
	s->u.s.fn = mk_prim(s->u.s.name, fn, min, max);
	s->u.s.flags |= SF_FBOUND;
}

/* ---- lists ---------------------------------------------------------------- */

L car(L x)
{
	if (x == NIL)
		return NIL;
	if (!CONSP(x))
		ctil_error(x, "CAR of non-list");
	return CAR(x);
}

L cdr(L x)
{
	if (x == NIL)
		return NIL;
	if (!CONSP(x))
		ctil_error(x, "CDR of non-list");
	return CDR(x);
}

L nth(int n, L x)
{
	while (n-- > 0)
		x = cdr(x);
	return car(x);
}

L list1(L a) { return cons(a, NIL); }
L list2(L a, L b) { return cons(a, list1(b)); }
L list3(L a, L b, L c) { return cons(a, list2(b, c)); }
L list4(L a, L b, L c, L d) { return cons(a, list3(b, c, d)); }

int list_length(L x)
{
	int n = 0;
	while (CONSP(x)) {
		n++;
		x = CDR(x);
	}
	return x == NIL ? n : -1;
}

L nreverse(L x)
{
	L r = NIL;
	while (CONSP(x)) {
		L n = CDR(x);
		CDR(x) = r;
		r = x;
		x = n;
	}
	return r;
}

L append2(L a, L b)
{
	L head = NIL, tail = NIL;
	if (a == NIL)
		return b;
	for (; CONSP(a); a = CDR(a)) {
		L c = cons(CAR(a), NIL);
		if (tail == NIL)
			head = c;
		else
			CDR(tail) = c;
		tail = c;
	}
	CDR(tail) = b;
	return head;
}

/* ---- files and errors ------------------------------------------------------ */

static const char *files[4096];
static int nfiles = 1; /* 0 = unknown */

int ctil_add_file(const char *path)
{
	if (nfiles >= 4096)
		return 0;
	files[nfiles] = ctil_strdup(path, strlen(path));
	return nfiles++;
}

const char *ctil_file_name(int id) { return id > 0 && id < nfiles ? files[id] : "?"; }

jmp_buf *ctil_err_jmp;
char ctil_err_msg[1024];
L ctil_cur_form;

void ctil_error(L form, const char *fmt, ...)
{
	va_list ap;
	int n = 0;
	L where = form && form->line ? form : ctil_cur_form;
	if (where && where->line)
		n = snprintf(ctil_err_msg, sizeof ctil_err_msg, "%s:%u: ", ctil_file_name(where->file),
			     where->line);
	va_start(ap, fmt);
	vsnprintf(ctil_err_msg + n, sizeof ctil_err_msg - (size_t)n, fmt, ap);
	va_end(ap);
	if (form && (form->kind != K_CONS || form->u.c.car)) {
		char *s = print_to_string(form, 1);
		size_t len = strlen(ctil_err_msg);
		snprintf(ctil_err_msg + len, sizeof ctil_err_msg - len, ": %.300s", s);
	}
	if (ctil_err_jmp)
		longjmp(*ctil_err_jmp, 1);
	fprintf(stderr, "ctil: %s\n", ctil_err_msg);
	exit(1);
}

/* ---- initialisation of the base symbols ------------------------------------ */

void lisp_init_symbols(void);
void lisp_init_symbols(void)
{
	NIL = intern("NIL");
	NIL->u.s.plist = NIL;
	NIL->u.s.value = NIL;
	NIL->u.s.flags |= SF_CONST | SF_BOUND;
	T = intern("T");
	T->u.s.plist = NIL;
	T->u.s.value = T;
	T->u.s.flags |= SF_CONST | SF_BOUND;
	S_QUOTE = intern("QUOTE");
	S_QUASI = intern("QUASIQUOTE");
	S_UNQUOTE = intern("UNQUOTE");
	S_UNQUOTE_SPLICING = intern("UNQUOTE-SPLICING");
	S_FUNCTION = intern("FUNCTION");
	S_LAMBDA = intern("LAMBDA");
	S_OPTIONAL = intern("&OPTIONAL");
	S_REST = intern("&REST");
	S_BODY = intern("&BODY");
	S_KEY = intern("&KEY");
	S_AUX = intern("&AUX");
	S_ALLOW_OTHER_KEYS = intern("&ALLOW-OTHER-KEYS");
	S_WHOLE = intern("&WHOLE");
	S_ENVIRONMENT = intern("&ENVIRONMENT");
	S_DECLARE = intern("DECLARE");
}
