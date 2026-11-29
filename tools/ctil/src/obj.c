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

/* ---- the garbage-collected heap ------------------------------------------- */

#define CHUNK_CELLS 65536

typedef struct chunk {
	struct obj *cells;
	size_t n;
} chunk;

static chunk *chunks;
static size_t nchunks, chunks_cap;
static L free_list;
static size_t cells_total, cells_free, alloc_since_gc, live_after_gc;
static char *stack_bottom;
int gc_enabled;
static L **roots;
static size_t nroots, roots_cap;
static void (**root_fns)(void);
static size_t nroot_fns, root_fns_cap;
static void (**pre_fns)(void);
static size_t npre_fns, pre_fns_cap;

void gc_pre_fn(void (*fn)(void))
{
	if (npre_fns == pre_fns_cap) {
		pre_fns_cap = pre_fns_cap ? pre_fns_cap * 2 : 8;
		pre_fns = realloc(pre_fns, pre_fns_cap * sizeof *pre_fns);
	}
	pre_fns[npre_fns++] = fn;
}
static L *mark_stack;
static size_t mark_sp, mark_cap;
static int gc_stats = -1;
static unsigned long gc_count;

void gc_init(void *bottom)
{
	stack_bottom = bottom;
	gc_enabled = 1;
}

void gc_root(L *p)
{
	if (nroots == roots_cap) {
		roots_cap = roots_cap ? roots_cap * 2 : 64;
		roots = realloc(roots, roots_cap * sizeof *roots);
	}
	roots[nroots++] = p;
}

void gc_root_fn(void (*fn)(void))
{
	if (nroot_fns == root_fns_cap) {
		root_fns_cap = root_fns_cap ? root_fns_cap * 2 : 16;
		root_fns = realloc(root_fns, root_fns_cap * sizeof *root_fns);
	}
	root_fns[nroot_fns++] = fn;
}

static void add_chunk(void)
{
	chunk c;
	size_t i, j;
	c.n = CHUNK_CELLS;
	c.cells = malloc(c.n * sizeof(struct obj));
	if (!c.cells) {
		fputs("ctil: out of memory\n", stderr);
		exit(2);
	}
	for (i = 0; i < c.n; i++) {
		c.cells[i].kind = K_FREE;
		c.cells[i].u.c.car = free_list;
		free_list = &c.cells[i];
	}
	if (nchunks == chunks_cap) {
		chunks_cap = chunks_cap ? chunks_cap * 2 : 64;
		chunks = realloc(chunks, chunks_cap * sizeof *chunks);
	}
	/* keep chunks sorted by address for the conservative lookup */
	for (i = 0; i < nchunks && chunks[i].cells < c.cells; i++)
		;
	for (j = nchunks; j > i; j--)
		chunks[j] = chunks[j - 1];
	chunks[i] = c;
	nchunks++;
	cells_total += c.n;
	cells_free += c.n;
}

/* the cell containing address p, or NULL */
static L cell_of(const void *p)
{
	size_t lo = 0, hi = nchunks;
	const char *a = p;
	while (lo < hi) {
		size_t mid = (lo + hi) / 2;
		const char *base = (const char *)chunks[mid].cells;
		if (a < base)
			hi = mid;
		else if (a >= base + chunks[mid].n * sizeof(struct obj))
			lo = mid + 1;
		else {
			L c = &chunks[mid].cells[(size_t)(a - base) / sizeof(struct obj)];
			return c->kind == K_FREE ? NULL : c;
		}
	}
	return NULL;
}

static void push_mark(L o)
{
	if (mark_sp == mark_cap) {
		mark_cap = mark_cap ? mark_cap * 2 : 4096;
		mark_stack = realloc(mark_stack, mark_cap * sizeof *mark_stack);
	}
	mark_stack[mark_sp++] = o;
}

void gc_mark(L o)
{
	if (!o || o->gcmark || o->kind == K_FREE)
		return;
	if (!cell_of(o))
		return; /* not a heap cell (static or arena object) */
	o->gcmark = 1;
	push_mark(o);
}

static void trace(L o)
{
	size_t i;
	switch (o->kind) {
	case K_CONS:
		gc_mark(o->u.c.car);
		gc_mark(o->u.c.cdr);
		break;
	case K_SYM:
		gc_mark(o->u.s.value);
		gc_mark(o->u.s.fn);
		gc_mark(o->u.s.plist);
		break;
	case K_FN:
		gc_mark(o->u.fn.name);
		gc_mark(o->u.fn.params);
		gc_mark(o->u.fn.body);
		gc_mark(o->u.fn.env);
		gc_mark(o->u.fn.fenv);
		break;
	case K_VEC:
		for (i = 0; i < o->u.vec.n; i++)
			gc_mark(o->u.vec.p[i]);
		break;
	case K_STRUCT:
		gc_mark(o->u.st.type);
		for (i = 0; i < o->u.st.n; i++)
			gc_mark(o->u.st.slots[i]);
		break;
	case K_HASH:
		for (i = 0; i < o->u.h.cap; i++)
			if (o->u.h.keys[i]) {
				gc_mark(o->u.h.keys[i]);
				gc_mark(o->u.h.vals[i]);
			}
		break;
	default:
		break;
	}
}

static void scan_range(const void *from, const void *to)
{
	const char *p = from, *e = to;
	uintptr_t a = ((uintptr_t)p + sizeof(void *) - 1) & ~(uintptr_t)(sizeof(void *) - 1);
	for (p = (const char *)a; p + sizeof(void *) <= e; p += sizeof(void *)) {
		void *w;
		memcpy(&w, p, sizeof w);
		gc_mark(cell_of(w));
	}
}

static L symtab_mark_all(void);

static void finalize(L o)
{
	switch (o->kind) {
	case K_STR:
		free(o->u.str.p);
		break;
	case K_VEC:
		free(o->u.vec.p);
		break;
	case K_STRUCT:
		free(o->u.st.slots);
		break;
	case K_HASH:
		free(o->u.h.keys);
		free(o->u.h.vals);
		break;
	case K_STREAM:
		free(o->u.sm.buf);
		break;
	case K_SYM:
		if (o->u.s.flags & SF_UNINTERNED)
			free((char *)o->u.s.name);
		break;
	default:
		break;
	}
}

static void gc_collect_inner(void)
{
	size_t i, j, freed = 0;
	char here;
	for (i = 0; i < npre_fns; i++)
		pre_fns[i]();
	/* roots */
	symtab_mark_all();
	for (i = 0; i < nroots; i++)
		gc_mark(*roots[i]);
	for (i = 0; i < nroot_fns; i++)
		root_fns[i]();
	if (stack_bottom) {
		char *lo = &here < stack_bottom ? &here : stack_bottom;
		char *hi = &here < stack_bottom ? stack_bottom : &here;
		scan_range(lo, hi);
	}
	while (mark_sp)
		trace(mark_stack[--mark_sp]);
	/* sweep */
	free_list = NULL;
	for (i = 0; i < nchunks; i++)
		for (j = 0; j < chunks[i].n; j++) {
			L c = &chunks[i].cells[j];
			if (c->kind == K_FREE) {
				c->u.c.car = free_list;
				free_list = c;
				freed++;
			} else if (!c->gcmark) {
				finalize(c);
				c->kind = K_FREE;
				c->u.c.car = free_list;
				free_list = c;
				freed++;
			} else
				c->gcmark = 0;
		}
	cells_free = freed;
	live_after_gc = cells_total - freed;
	alloc_since_gc = 0;
	gc_count++;
	if (gc_stats < 0)
		gc_stats = getenv("CTIL_GC_STATS") != NULL;
	if (gc_stats)
		fprintf(stderr, "ctil: gc %lu: %zu live cells of %zu (%zu MiB)\n", gc_count, live_after_gc, cells_total,
			cells_total * sizeof(struct obj) >> 20);
}

void gc_collect(void)
{
	jmp_buf regs; /* spill callee-saved registers onto the stack */
	if (setjmp(regs) == 0)
		gc_collect_inner();
}

static long gc_stress = -1; /* CTIL_GC_STRESS=N: collect every N allocations */

L obj_new(int kind)
{
	L o;
	if (gc_stress < 0) {
		const char *e = getenv("CTIL_GC_STRESS");
		gc_stress = e ? atol(e) : 0;
	}
	if (gc_stress > 0 && gc_enabled && alloc_since_gc >= (size_t)gc_stress)
		gc_collect();
	if (!free_list || (gc_enabled && alloc_since_gc > 1000000 && alloc_since_gc > live_after_gc)) {
		if (gc_enabled && alloc_since_gc > 100000)
			gc_collect();
		if (!free_list || cells_free < cells_total / 4)
			add_chunk();
	}
	o = free_list;
	free_list = o->u.c.car;
	cells_free--;
	alloc_since_gc++;
	memset(o, 0, sizeof *o);
	o->kind = (unsigned char)kind;
	return o;
}

L obj_clone(L o)
{
	L c = obj_new(o->kind);
	unsigned char k = c->kind;
	*c = *o;
	c->kind = k;
	c->gcmark = 0;
	return c;
}

static L new_obj(int kind) { return obj_new(kind); }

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

#define SMALL_MIN (-256)
#define SMALL_MAX 1023
static L small_ints[SMALL_MAX - SMALL_MIN + 1];

static void mark_small_ints(void)
{
	int i;
	for (i = 0; i <= SMALL_MAX - SMALL_MIN; i++)
		gc_mark(small_ints[i]);
}

L mk_int(iv v)
{
	L o;
	if (iv_fits_i64(v) && iv_to_i64(v) >= SMALL_MIN && iv_to_i64(v) <= SMALL_MAX) {
		int k = (int)iv_to_i64(v) - SMALL_MIN;
		if (!small_ints[k]) {
			static int rooted;
			if (!rooted) {
				rooted = 1;
				gc_root_fn(mark_small_ints);
			}
			small_ints[k] = new_obj(K_INT);
			small_ints[k]->u.i = v;
		}
		return small_ints[k];
	}
	o = new_obj(K_INT);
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
	o->u.str.p = malloc(n + 1);
	memcpy(o->u.str.p, p, n);
	o->u.str.p[n] = 0;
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
	o->u.vec.p = malloc((n ? n : 1) * sizeof(L));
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

static L symtab_mark_all(void)
{
	size_t i;
	for (i = 0; i < symtab_cap; i++)
		if (symtab[i])
			gc_mark(symtab[i]);
	gc_mark(ctil_cur_form);
	return NIL;
}

L make_symbol(const char *name)
{
	size_t n = strlen(name);
	char *copy = malloc(n + 1);
	L s;
	memcpy(copy, name, n + 1);
	s = new_symbol(copy);
	s->u.s.flags |= SF_UNINTERNED;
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
