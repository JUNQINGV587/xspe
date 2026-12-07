/* SPDX-License-Identifier: GPL-3.0-or-later
   rx.c: CMake's regular expressions ([CMAKE]: cmake-commands(7), string(), "Regex Specification"): ^ $ . [ ]
   [^ ] with ranges, * + ? on the atom before them, | and ( ), up to nine groups, \ before a character for that
   character. The matching is CMake's, not POSIX's: of the alternatives and repeats, the first that lets the
   whole expression match wins (a repeat takes as much as it can first), not the longest. POSIX's leftmost-longest
   rule gives other groups: "(\([^)]*\)|[^ ]+)" against "(:msaa))" is "(:msaa)" in CMake and "(:msaa))" in POSIX.

   The expression becomes a program of a backtracking machine: a split tries its first branch, and keeps the
   second on a stack for when the first fails, so the first branch is preferred. The stack is the program's
   own, not C's, so a .* over a long subject needs no deep recursion. */
#include "port.h"
#include "rx.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { I_CHAR, I_ANY, I_SET, I_BOL, I_EOL, I_SPLIT, I_JMP, I_SAVE, I_MARK, I_CHECK, I_MATCH };

typedef struct {
	int op, x, y;
	unsigned char *set; /* I_SET: 32 bytes, a bit for each byte value */
} Inst;

/* the parse: a tree of nodes */
enum { N_CHAR, N_ANY, N_SET, N_BOL, N_EOL, N_CAT, N_ALT, N_GROUP, N_STAR, N_PLUS, N_QUEST, N_EMPTY };

typedef struct Node {
	int kind, c, group;
	unsigned char set[32];
	struct Node *a, *b;
} Node;

struct Rx {
	Inst *prog;
	int n, nloops;
	int first; /* the byte every match starts with, or -1 */
};

typedef struct {
	const char *p;
	int ngroups;
	const char *err;
	Node **all;
	int nall, cap;
} Parser;

static Node *node(Parser *ps, int kind)
{
	Node *n = calloc(1, sizeof *n);
	if (!n)
		abort();
	n->kind = kind;
	if (ps->nall == ps->cap) {
		ps->cap = ps->cap ? 2 * ps->cap : 64;
		ps->all = realloc(ps->all, (size_t)ps->cap * sizeof *ps->all);
		if (!ps->all)
			abort();
	}
	ps->all[ps->nall++] = n;
	return n;
}

static Node *parse_alt(Parser *ps);

static Node *parse_atom(Parser *ps)
{
	char c = *ps->p;
	Node *n;
	switch (c) {
	case '(': {
		ps->p++;
		int g = ++ps->ngroups;
		Node *in = parse_alt(ps);
		if (ps->err)
			return NULL;
		if (*ps->p != ')') {
			ps->err = "a ( without its )";
			return NULL;
		}
		ps->p++;
		n = node(ps, N_GROUP);
		n->group = g;
		n->a = in;
		return n;
	}
	case '[': {
		ps->p++;
		n = node(ps, N_SET);
		int neg = 0;
		if (*ps->p == '^')
			neg = 1, ps->p++;
		int first = 1;
		while (*ps->p && (*ps->p != ']' || first)) {
			unsigned char lo = (unsigned char)*ps->p++, hi = lo;
			if (ps->p[0] == '-' && ps->p[1] && ps->p[1] != ']') {
				hi = (unsigned char)ps->p[1];
				ps->p += 2;
			}
			for (int k = lo; k <= hi; k++)
				n->set[k >> 3] |= (unsigned char)(1 << (k & 7));
			first = 0;
		}
		if (*ps->p != ']') {
			ps->err = "a [ without its ]";
			return NULL;
		}
		ps->p++;
		if (neg)
			for (int k = 0; k < 32; k++)
				n->set[k] = (unsigned char)~n->set[k];
		n->set[0] &= 0xfe; /* never the terminating zero */
		return n;
	}
	case '.': ps->p++; return node(ps, N_ANY);
	case '^': ps->p++; return node(ps, N_BOL);
	case '$': ps->p++; return node(ps, N_EOL);
	case '\\':
		ps->p++;
		if (!*ps->p) {
			ps->err = "a \\ at the end";
			return NULL;
		}
		n = node(ps, N_CHAR);
		n->c = (unsigned char)*ps->p++;
		return n;
	default:
		ps->p++;
		n = node(ps, N_CHAR);
		n->c = (unsigned char)c;
		return n;
	}
}

static Node *parse_cat(Parser *ps)
{
	Node *left = NULL;
	while (*ps->p && *ps->p != '|' && *ps->p != ')') {
		if (!left && (*ps->p == '*' || *ps->p == '+' || *ps->p == '?')) {
			ps->err = "a repeat with nothing before it";
			return NULL;
		}
		Node *a = parse_atom(ps);
		if (ps->err)
			return NULL;
		while (*ps->p == '*' || *ps->p == '+' || *ps->p == '?') {
			Node *r = node(ps, *ps->p == '*' ? N_STAR : *ps->p == '+' ? N_PLUS : N_QUEST);
			r->a = a;
			a = r;
			ps->p++;
		}
		if (!left) {
			left = a;
		} else {
			Node *c = node(ps, N_CAT);
			c->a = left, c->b = a;
			left = c;
		}
	}
	return left ? left : node(ps, N_EMPTY);
}

static Node *parse_alt(Parser *ps)
{
	Node *left = parse_cat(ps);
	while (!ps->err && *ps->p == '|') {
		ps->p++;
		Node *right = parse_cat(ps);
		if (ps->err)
			return NULL;
		Node *n = node(ps, N_ALT);
		n->a = left, n->b = right;
		left = n;
	}
	return left;
}

static int size(const Node *n)
{
	switch (n->kind) {
	case N_CAT: return size(n->a) + size(n->b);
	case N_ALT: return 2 + size(n->a) + size(n->b);
	case N_GROUP: return 2 + size(n->a);
	case N_STAR: return 4 + size(n->a);
	case N_PLUS: return 3 + size(n->a);
	case N_QUEST: return 1 + size(n->a);
	case N_EMPTY: return 0;
	default: return 1;
	}
}

static int emit(Rx *r, const Node *n, int pc)
{
	Inst *I = r->prog;
	switch (n->kind) {
	case N_CHAR: I[pc] = (Inst){I_CHAR, n->c, 0, NULL}; return pc + 1;
	case N_ANY: I[pc] = (Inst){I_ANY, 0, 0, NULL}; return pc + 1;
	case N_BOL: I[pc] = (Inst){I_BOL, 0, 0, NULL}; return pc + 1;
	case N_EOL: I[pc] = (Inst){I_EOL, 0, 0, NULL}; return pc + 1;
	case N_SET: {
		unsigned char *s = malloc(32);
		if (!s)
			abort();
		memcpy(s, n->set, 32);
		I[pc] = (Inst){I_SET, 0, 0, s};
		return pc + 1;
	}
	case N_EMPTY: return pc;
	case N_CAT: return emit(r, n->b, emit(r, n->a, pc));
	case N_ALT: {
		/* split L1 L2; L1: a; jmp END; L2: b; END: */
		int split = pc;
		int l1 = pc + 1;
		int jmp = emit(r, n->a, l1);
		int l2 = jmp + 1;
		int end = emit(r, n->b, l2);
		I[split] = (Inst){I_SPLIT, l1, l2, NULL};
		I[jmp] = (Inst){I_JMP, end, 0, NULL};
		return end;
	}
	case N_GROUP: {
		I[pc] = (Inst){I_SAVE, 2 * n->group, 0, NULL};
		int e = emit(r, n->a, pc + 1);
		I[e] = (Inst){I_SAVE, 2 * n->group + 1, 0, NULL};
		return e + 1;
	}
	case N_STAR: {
		/* L1: split L2 END; L2: mark k; a; check k; jmp L1; END: (check: an empty pass ends the loop) */
		int k = r->nloops++;
		int l1 = pc, l2 = pc + 1;
		I[l2] = (Inst){I_MARK, k, 0, NULL};
		int e = emit(r, n->a, l2 + 1);
		I[e] = (Inst){I_CHECK, k, 0, NULL};
		I[e + 1] = (Inst){I_JMP, l1, 0, NULL};
		I[l1] = (Inst){I_SPLIT, l2, e + 2, NULL};
		return e + 2;
	}
	case N_PLUS: {
		/* L1: mark k; a; check k; split L1 END; END: */
		int k = r->nloops++;
		I[pc] = (Inst){I_MARK, k, 0, NULL};
		int e = emit(r, n->a, pc + 1);
		I[e] = (Inst){I_CHECK, k, 0, NULL};
		I[e + 1] = (Inst){I_SPLIT, pc, e + 2, NULL};
		return e + 2;
	}
	case N_QUEST: {
		int e = emit(r, n->a, pc + 1);
		I[pc] = (Inst){I_SPLIT, pc + 1, e, NULL};
		return e;
	}
	}
	return pc;
}

Rx *rx_compile(const char *pat, char *err, unsigned long errsize)
{
	Parser ps = {pat, 0, NULL, NULL, 0, 0};
	Node *root = parse_alt(&ps);
	if (!ps.err && *ps.p == ')')
		ps.err = "a ) without its (";
	if (!ps.err && ps.ngroups > 9)
		ps.err = "more than 9 groups";
	Rx *r = NULL;
	if (!ps.err) {
		r = calloc(1, sizeof *r);
		if (!r)
			abort();
		/* save 0, the expression, save 1, match */
		r->n = size(root) + 3;
		r->prog = calloc((size_t)r->n, sizeof *r->prog);
		if (!r->prog)
			abort();
		r->prog[0] = (Inst){I_SAVE, 0, 0, NULL};
		int e = emit(r, root, 1);
		r->prog[e] = (Inst){I_SAVE, 1, 0, NULL};
		r->prog[e + 1] = (Inst){I_MATCH, 0, 0, NULL};
		r->first = r->prog[1].op == I_CHAR ? r->prog[1].x : -1;
	} else if (err && errsize) {
		snprintf(err, errsize, "%s", ps.err);
	}
	for (int i = 0; i < ps.nall; i++)
		free(ps.all[i]);
	free(ps.all);
	return r;
}

void rx_free(Rx *r)
{
	if (!r)
		return;
	for (int i = 0; i < r->n; i++)
		free(r->prog[i].set);
	free(r->prog);
	free(r);
}

/* the stack: a thread to try (pc, sp), or a slot to put back as it was (pc < 0: -1 - slot) */
typedef struct {
	int pc;
	const char *sp;
} Entry;

typedef struct {
	Entry *v;
	size_t n, cap;
} Stack;

static void push(Stack *st, int pc, const char *sp)
{
	if (st->n == st->cap) {
		st->cap = st->cap ? 2 * st->cap : 64;
		st->v = realloc(st->v, st->cap * sizeof *st->v);
		if (!st->v)
			abort();
	}
	st->v[st->n++] = (Entry){pc, sp};
}

static int run(const Rx *r, const char *begin, const char *start, int notbol, const char **slots, Stack *st)
{
	/* slots: 20 for the groups, then one for each loop's mark */
	int nslots = 20 + r->nloops;
	for (int i = 0; i < nslots; i++)
		slots[i] = NULL;
	st->n = 0;
	push(st, 0, start);
	while (st->n) {
		Entry e = st->v[--st->n];
		if (e.pc < 0) {
			slots[-1 - e.pc] = e.sp;
			continue;
		}
		int pc = e.pc;
		const char *sp = e.sp;
		for (;;) {
			const Inst *in = &r->prog[pc];
			switch (in->op) {
			case I_CHAR:
				if ((unsigned char)*sp != in->x || !*sp)
					goto fail;
				sp++, pc++;
				continue;
			case I_ANY:
				if (!*sp)
					goto fail;
				sp++, pc++;
				continue;
			case I_SET:
				if (!(in->set[(unsigned char)*sp >> 3] & 1 << ((unsigned char)*sp & 7)))
					goto fail;
				sp++, pc++;
				continue;
			case I_BOL:
				if (sp != begin || notbol)
					goto fail;
				pc++;
				continue;
			case I_EOL:
				if (*sp)
					goto fail;
				pc++;
				continue;
			case I_SPLIT:
				push(st, in->y, sp);
				pc = in->x;
				continue;
			case I_JMP: pc = in->x; continue;
			case I_SAVE:
			case I_MARK: {
				int slot = in->op == I_SAVE ? in->x : 20 + in->x;
				push(st, -1 - slot, slots[slot]);
				slots[slot] = sp;
				pc++;
				continue;
			}
			case I_CHECK:
				if (slots[20 + in->x] == sp)
					goto fail;
				pc++;
				continue;
			case I_MATCH: return 1;
			}
		}
	fail:;
	}
	return 0;
}

int rx_exec(const Rx *r, const char *s, RxMatch *g, int notbol)
{
	const char **slots = malloc((size_t)(20 + r->nloops) * sizeof *slots);
	if (!slots)
		abort();
	Stack st = {0};
	int ok = 0;
	for (const char *p = s;; p++) {
		if (r->first >= 0) {
			p = strchr(p, r->first);
			if (!p || !r->first)
				break;
		}
		if (run(r, s, p, notbol, slots, &st)) {
			ok = 1;
			break;
		}
		if (!*p)
			break;
	}
	if (g)
		for (int i = 0; i < 10; i++) {
			int set = ok && slots[2 * i] && slots[2 * i + 1];
			g[i].so = set ? (long)(slots[2 * i] - s) : -1;
			g[i].eo = set ? (long)(slots[2 * i + 1] - s) : -1;
		}
	free(slots);
	free(st.v);
	return ok;
}
