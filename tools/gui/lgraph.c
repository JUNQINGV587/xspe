/* SPDX-License-Identifier: GPL-3.0-or-later
   lgraph.c: a Lisp form as a graph (lgraph.h). */
#include "port.h"
#include "lgraph.h"
#include "cmk.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

/* the colours: in the VGA's 6x6x6 cube, so that the 320x200 screen shows them as they are */
static const uint32_t fill[G_NKIND] = {0xffcc66, 0xccccff, 0xffccff, 0xccffcc, 0xff9999, 0x99ccff, 0xffff99, 0xffffff};
static const char *const kname[G_NKIND] = {"number", "symbol", "keyword", "string", "form/macro", "call", "infix", "data"};
static const char *const kshort[G_NKIND] = {"num", "sym", "key", "str", "form", "call", "infix", "data"};
static const char *const ktip[G_NKIND] = {
	"a number: 12, -3, 1.5d0, #x1F",
	"a symbol: a variable, a constant, a function's name as data; choose it to go to its definition",
	"a keyword: :foo",
	"a string or a character: \"...\", #\\a",
	"a special form or a macro (let, if, cond, setf, defun, def...): its arguments are not all evaluated",
	"a function's call: its arguments are evaluated, then passed",
	"simple arithmetic, comparison or logic on atoms, written infix: (+ 5 1) is 5 + 1",
	"a list that is data: bindings, a lambda list, a quoted list"};

enum { INK = 0x000000, EDGE = 0x5c5c5c, PAPER = 0xffffff };

const char *graph_kind_name(int k) { return k >= 0 && k < G_NKIND ? kname[k] : ""; }
const char *graph_kind_tip(int k) { return k >= 0 && k < G_NKIND ? ktip[k] : ""; }

/* ---- what a form is ---- */

/* the special operators of Common Lisp (CLHS 3.1.2.1.2.1) and the standard macros the tree's code uses most; a
   head that starts with def, define- or with- is a macro too (the tree's own definers) */
static const char *const specials[] = {
	"block", "catch", "eval-when", "flet", "function", "go", "if", "labels", "let", "let*", "load-time-value",
	"locally", "macrolet", "multiple-value-call", "multiple-value-prog1", "progn", "progv", "quote",
	"return-from", "setq", "symbol-macrolet", "tagbody", "the", "throw", "unwind-protect",
	/* macros */
	"and", "or", "when", "unless", "cond", "case", "ecase", "ccase", "typecase", "etypecase", "ctypecase", "do",
	"do*", "dolist", "dotimes", "loop", "lambda", "setf", "psetf", "psetq", "incf", "decf", "push", "pop",
	"pushnew", "return", "prog1", "prog2", "prog", "prog*", "multiple-value-bind", "multiple-value-setq",
	"destructuring-bind", "declare", "assert", "check-type", "handler-case", "handler-bind", "ignore-errors",
	"in-package", "rotatef", "shiftf", "nth-value", "time", "trace", "step", "declaim", "proclaim", NULL};

static int (*macro_test)(const char *name);

void graph_macro_test(int (*is_macro)(const char *name)) { macro_test = is_macro; }

static int is_special(const char *h)
{
	if (macro_test && macro_test(h))
		return 1;
	if (!strncmp(h, "def", 3) || !strncmp(h, "with-", 5))
		return 1;
	for (int i = 0; specials[i]; i++)
		if (!strcmp(h, specials[i]))
			return 1;
	return 0;
}

/* how a form's elements read: CODE; DATA (a lambda list, a quoted list: brackets all the way down); DATA_BIND (a
   list of bindings); BINDING (one of them: (name value...), its value code) */
enum { CODE, DATA, DATA_BIND, BINDING };

/* the forms whose argument AT is bindings or a lambda list: data, not calls */
static int data_arg(const char *h, int at)
{
	static const char *const one[] = {"let", "let*", "flet", "labels", "macrolet", "symbol-macrolet", "lambda",
					  "multiple-value-bind", "destructuring-bind", "do", "do*", "prog", "prog*",
					  "dolist", "dotimes", "with-slots", "handler-case", "handler-bind", "declare", NULL};
	for (int i = 0; one[i]; i++)
		if (!strcmp(h, one[i])) {
			/* bindings ((name value) ...): DATA_BIND; a lambda list or a declaration: DATA */
			static const char *const bind[] = {"let", "let*", "flet", "labels", "macrolet", "symbol-macrolet",
							   "do", "do*", "prog", "prog*", NULL};
			for (int k = 0; bind[k]; k++)
				if (!strcmp(h, bind[k]))
					return at == 1 ? DATA_BIND : 0;
			return at == 1 || !strcmp(h, "declare") ? DATA : 0;
		}
	/* (defun name (args) ...), (defmacro name (args) ...) and the tree's definers' lambda lists */
	if (!strcmp(h, "defun") || !strcmp(h, "defmacro") || !strcmp(h, "defgeneric") || !strcmp(h, "defmethod") ||
	    !strcmp(h, "define-compiler-macro") || !strcmp(h, "deftype"))
		return at == 2;
	return 0;
}

/* the operators written infix, and how */
static const struct {
	const char *op, *in;
	int unary; /* 1: OP x, 2: x OP 1 (1+ 1-), 0: binary or more */
} infix[] = {
	{"+", "+", 0},	      {"-", "-", 0},	   {"*", "*", 0},	{"/", "/", 0},	   {"=", "=", 0},
	{"/=", "/=", 0},      {"<", "<", 0},	   {">", ">", 0},	{"<=", "<=", 0},   {">=", ">=", 0},
	{"and", "and", 0},    {"or", "or", 0},	   {"not", "not ", 1},	{"logand", "&", 0}, {"logior", "|", 0},
	{"logxor", "^", 0},   {"lognot", "~", 1},  {"eq", "eq", 0},	{"eql", "eql", 0}, {"mod", "mod", 0},
	{"rem", "rem", 0},    {"1+", "+", 2},	   {"1-", "-", 2},	{"zerop", "= 0", 3}, {"logtest", "&?", 0},
};

/* X written infix into OUT (SIZE bytes), its operands atoms or written so themselves: 0 when it cannot be */
static int infix_text(const Sx *x, char *out, size_t size, int depth)
{
	if (!x)
		return 0;
	if (x->kind == SX_PREFIX && x->n == 1 && !strcmp(x->text, ",") && x->kids[0]->kind == SX_SYM) {
		/* ,v in a template: the value put there */
		char in[80];
		if (!infix_text(x->kids[0], in, sizeof in, depth))
			return 0;
		return snprintf(out, size, ",%s", in) < (int)size;
	}
	if (x->kind == SX_NUM || x->kind == SX_SYM || x->kind == SX_KEY) {
		if (strlen(x->text) + 1 > size)
			return 0;
		snprintf(out, size, "%s", x->text);
		if (x->kind == SX_SYM)
			for (char *p = out; *p; p++)
				if (*p >= 'A' && *p <= 'Z')
					*p = (char)(*p + 32);
		return 1;
	}
	char h[32];
	if (depth > 3 || !sx_head(x, h, sizeof h) || x->n < 2)
		return 0;
	int op = -1;
	for (size_t i = 0; i < sizeof infix / sizeof *infix; i++)
		if (!strcmp(h, infix[i].op))
			op = (int)i;
	if (op < 0)
		return 0;
	int un = infix[op].unary;
	if ((un && x->n != 2) || (!un && x->n < 3 && strcmp(h, "-")))
		return 0;
	char buf[96] = "", arg[96];
	size_t k = 0;
	for (int i = 1; i < x->n; i++) {
		if (!infix_text(x->kids[i], arg, sizeof arg, depth + 1))
			return 0;
		int nest = x->kids[i]->kind == SX_LIST && !(un == 0 && x->n == 2);
		const char *sep = i == 1 ? "" : infix[op].in;
		k += (size_t)snprintf(buf + k, k < sizeof buf ? sizeof buf - k : 0, "%s%s%s%s%s", i == 1 ? "" : " ", sep,
				      i == 1 ? "" : " ", nest ? "(" : "", arg);
		if (nest)
			k += (size_t)snprintf(buf + k, k < sizeof buf ? sizeof buf - k : 0, ")");
		if (k >= sizeof buf)
			return 0;
	}
	int n;
	if (un == 1)
		n = snprintf(out, size, "%s%s", infix[op].in, buf);
	else if (un == 2)
		n = snprintf(out, size, "%s %s 1", buf, infix[op].in);
	else if (un == 3)
		n = snprintf(out, size, "%s %s", buf, infix[op].in);
	else if (x->n == 2) /* (- x) */
		n = snprintf(out, size, "-%s", buf);
	else
		n = snprintf(out, size, "%s", buf);
	return n > 0 && (size_t)n < size && n <= 40;
}

/* ---- building ---- */

static int add(Graph *g, int parent, int depth)
{
	if (g->n == g->cap) {
		g->cap = g->cap ? 2 * g->cap : 256;
		g->v = xrealloc(g->v, (size_t)g->cap * sizeof *g->v);
	}
	GNode *q = &g->v[g->n];
	memset(q, 0, sizeof *q);
	q->parent = parent;
	q->depth = depth;
	return g->n++;
}

/* node I is KIND, TEXT, from SX */
static void set(Graph *g, int i, int kind, const char *text, const Sx *sx)
{
	GNode *q = &g->v[i];
	q->kind = kind;
	snprintf(q->text, sizeof q->text, "%s", text);
	if (strlen(text) >= sizeof q->text)
		strcpy(q->text + sizeof q->text - 4, "...");
	q->sx = sx;
}

static void make(Graph *g, int i, const Sx *x, const char *pre, int data);

/* the children of node I, from the forms KIDS[from..n), in a row of their own (kid0..kid0+nkids-1) */
static void make_kids(Graph *g, int i, Sx *const *kids, int from, int n, int data, const char *head)
{
	int cnt = n - from;
	if (cnt <= 0)
		return;
	int depth = g->v[i].depth + 1, first = g->n;
	for (int k = 0; k < cnt; k++)
		add(g, i, depth);
	g->v[i].kid0 = first, g->v[i].nkids = cnt;
	for (int k = 0; k < cnt; k++)
	{
		int d = data == DATA_BIND ? BINDING : data == BINDING ? CODE : data;
		if (d == CODE && head)
			d = data_arg(head, from + k);
		make(g, first + k, kids[from + k], "", d);
	}
}

static void make(Graph *g, int i, const Sx *x, const char *pre, int data)
{
	char t[128];
	switch (x->kind) {
	case SX_NUM: snprintf(t, sizeof t, "%s%s", pre, x->text); set(g, i, G_NUM, t, x); return;
	case SX_SYM: {
		char nm[100];
		snprintf(nm, sizeof nm, "%s", x->text);
		for (char *p = nm; *p; p++)
			if (*p >= 'A' && *p <= 'Z')
				*p = (char)(*p + 32);
		snprintf(t, sizeof t, "%s%s", pre, nm);
		set(g, i, G_SYM, t, x);
		return;
	}
	case SX_KEY: snprintf(t, sizeof t, "%s%s", pre, x->text); set(g, i, G_KEY, t, x); return;
	case SX_STR:
		snprintf(t, sizeof t, "%s\"%.40s\"", pre, x->text);
		for (char *p = t; *p; p++)
			if (*p == '\n' || *p == '\t')
				*p = ' ';
		set(g, i, G_STR, t, x);
		return;
	case SX_CHAR: snprintf(t, sizeof t, "%s%s", pre, x->text); set(g, i, G_STR, t, x); return;
	case SX_PREFIX:
		if (!x->n) {
			set(g, i, G_SYM, x->text, x);
			return;
		}
		if (x->text[0] == '#' && (x->text[1] == '+' || x->text[1] == '-')) {
			/* #+feature form: the condition, the form under it */
			snprintf(t, sizeof t, "%s%s%s", pre, x->text, x->kids[0]->text ? x->kids[0]->text : "");
			set(g, i, G_SPECIAL, t, x);
			if (x->n > 1)
				make_kids(g, i, x->kids, 1, 2, data, NULL);
			return;
		}
		snprintf(t, sizeof t, "%s%s", pre, x->text);
		/* a quoted form is data */
		make(g, i, x->kids[0], t, !strcmp(x->text, "'") ? DATA : data);
		return;
	default: break;
	}
	if (x->n == 0) {
		snprintf(t, sizeof t, "%s()", pre);
		set(g, i, G_SYM, t, x);
		return;
	}
	char h[64];
	size_t pl = strlen(pre);
	if (!data && x->kind == SX_LIST && x->kids[0]->kind == SX_SYM && infix_text(x, t + pl, sizeof t - pl - 1, 0)) {
		memcpy(t, pre, pl);
		set(g, i, G_INFIX, t, x);
		return;
	}
	if (data || x->kind == SX_VEC || !sx_head(x, h, sizeof h)) {
		if (data == BINDING && x->kind == SX_LIST && x->kids[0]->kind == SX_SYM && x->n > 1) {
			/* a binding (name value...): named by its name, its value code again */
			sx_name(x->kids[0], h, sizeof h);
			snprintf(t, sizeof t, "%s%s", pre, h);
			set(g, i, G_LIST, t, x);
			make_kids(g, i, x->kids, 1, x->n, BINDING, NULL);
			return;
		}
		/* data, or a list whose head is not a symbol: brackets around all its elements */
		snprintf(t, sizeof t, "%s%s", pre, x->kind == SX_VEC ? "#( )" : "( )");
		set(g, i, G_LIST, t, x);
		make_kids(g, i, x->kids, 0, x->n, data, NULL);
		return;
	}
	snprintf(t, sizeof t, "%s%s", pre, h);
	set(g, i, is_special(h) ? G_SPECIAL : G_CALL, t, x);
	/* (quote x) keeps its argument as data */
	make_kids(g, i, x->kids, 1, x->n, !strcmp(h, "quote"), h);
}

/* the subtree sizes, and the rows the leaves take with nodes deeper than LIMIT closed */
static int rows_at(const Graph *g, int i, int limit)
{
	const GNode *q = &g->v[i];
	if (!q->nkids || q->depth >= limit)
		return 1;
	int r = 0;
	for (int k = 0; k < q->nkids; k++)
		r += rows_at(g, q->kid0 + k, limit);
	return r;
}

static int count_under(Graph *g, int i)
{
	int n = 0;
	for (int k = 0; k < g->v[i].nkids; k++)
		n += 1 + count_under(g, g->v[i].kid0 + k);
	g->v[i].hidden = n;
	return n;
}

void graph_build(Graph *g, const Sx *form, int rows)
{
	g->n = 0;
	g->w = g->h = 0;
	if (!form)
		return;
	add(g, -1, 0);
	make(g, 0, form, "", 0);
	count_under(g, 0);
	int maxd = 0;
	for (int i = 0; i < g->n; i++)
		if (g->v[i].depth > maxd)
			maxd = g->v[i].depth;
	int limit = maxd + 1;
	if (rows > 0)
		while (limit > 1 && rows_at(g, 0, limit) > rows)
			limit--;
	for (int i = 0; i < g->n; i++)
		g->v[i].closed = g->v[i].nkids && g->v[i].depth >= limit;
	graph_layout(g);
}

void graph_free(Graph *g)
{
	free(g->v);
	memset(g, 0, sizeof *g);
}

/* ---- the picture ---- */

static int small(void) { return draw_is_small(); }
static int node_h(void) { return font_h(FONT_R) + (small() ? 4 : 8); }
static int row_gap(void) { return small() ? 2 : 5; }
static int col_gap(void) { return small() ? 8 : 18; }

/* a node with a subtree ends in its marker: "-" open, "+N" closed (N nodes under it); choosing the marker opens
   or closes the subtree */
static void marker_of(const GNode *q, char *out, size_t size)
{
	if (!q->nkids)
		out[0] = 0;
	else if (q->closed)
		snprintf(out, size, "+%d", q->hidden);
	else
		snprintf(out, size, "-");
}

static int marker_w(const GNode *q)
{
	char m[16];
	marker_of(q, m, sizeof m);
	return m[0] ? text_width(m, -1, FONT_R) + (small() ? 4 : 8) : 0;
}

static int node_w(const GNode *q)
{
	int h = node_h(), w = text_width(q->text, -1, q->kind == G_SPECIAL ? FONT_B : FONT_R) + (small() ? 6 : 12);
	if (q->kind == G_NUM || q->kind == G_INFIX)
		w += h / 2;
	if (q->kind == G_CALL || q->kind == G_STR || q->kind == G_LIST)
		w += small() ? 3 : 6;
	return w + marker_w(q);
}

static void place(Graph *g, int i, int x, int *y)
{
	GNode *q = &g->v[i];
	q->shown = 1;
	q->x = x;
	q->w = node_w(q);
	q->h = node_h();
	if (q->nkids && !q->closed) {
		for (int k = 0; k < q->nkids; k++)
			place(g, q->kid0 + k, x + q->w + col_gap(), y);
		const GNode *a = &g->v[q->kid0], *b = &g->v[q->kid0 + q->nkids - 1];
		q->y = (a->y + b->y) / 2;
	} else {
		q->y = *y;
		*y += q->h + row_gap();
	}
	if (q->x + q->w > g->w)
		g->w = q->x + q->w;
}

void graph_layout(Graph *g)
{
	for (int i = 0; i < g->n; i++)
		g->v[i].shown = 0;
	g->w = 0;
	int y = 0;
	if (g->n)
		place(g, 0, 0, &y);
	g->h = y;
}

/* the inset of row R of a shape W x H from each side */
static int inset(int kind, int w, int h, int r)
{
	if (kind == G_NUM) {
		int d = 2 * r - (h - 1);
		return (d < 0 ? -d : d) / 4 + 0 * w;
	}
	if (kind == G_INFIX) {
		double R = h / 2.0, dy = fabs(r + 0.5 - h / 2.0);
		double in = R - sqrt(R * R - dy * dy > 0 ? R * R - dy * dy : 0);
		return (int)(in + 0.5);
	}
	if (kind == G_KEY) {
		int c = small() ? 2 : 4, e = r < h - 1 - r ? r : h - 1 - r;
		return e < c ? c - e : 0;
	}
	return 0;
}

static void shape(Canvas *c, int x, int y, int w, int h, int kind)
{
	uint32_t f = fill[kind];
	int prevl = -1;
	for (int r = 0; r < h; r++) {
		int in = inset(kind, w, h, r);
		if (w - 2 * in > 0)
			cv_fill(c, x + in, y + r, w - 2 * in, 1, f);
		/* the outline: the ends of the row, joined to the row above */
		int a = in, b = prevl < 0 ? in : prevl;
		int lo = a < b ? a : b, hi = a < b ? b : a;
		cv_fill(c, x + lo, y + r, hi - lo + 1, 1, INK);
		cv_fill(c, x + w - 1 - hi, y + r, hi - lo + 1, 1, INK);
		prevl = in;
	}
	int t = inset(kind, w, h, 0), bt = inset(kind, w, h, h - 1);
	cv_fill(c, x + t, y, w - 2 * t, 1, INK);
	cv_fill(c, x + bt, y + h - 1, w - 2 * bt, 1, INK);
	int d = small() ? 2 : 3;
	switch (kind) {
	case G_SPECIAL:
		/* a doubled outline: inside it on the large screen, a second line on the small one's 8x8 letters */
		if (small())
			cv_rect(c, (Rect){x + 1, y + 1, w - 3, h - 3}, INK);
		else
			cv_rect(c, (Rect){x + 2, y + 2, w - 5, h - 5}, INK);
		break;
	case G_CALL: cv_fill(c, x + 1, y + 1, d, h - 2, 0x3366cc); break;
	case G_STR:
		cv_fill(c, x + d, y, 1, h, INK);
		cv_fill(c, x + w - 1 - d, y, 1, h, INK);
		break;
	case G_LIST:
		/* brackets: the box's sides with short ends, its top and bottom opened */
		cv_fill(c, x + d + 1, y, w - 2 * d - 2, 1, PAPER);
		cv_fill(c, x + d + 1, y + h - 1, w - 2 * d - 2, 1, PAPER);
		break;
	}
}

static void draw_node(Canvas *c, const GNode *q, int x, int y)
{
	shape(c, x, y, q->w, q->h, q->kind);
	int font = q->kind == G_SPECIAL ? FONT_B : FONT_R, mw = marker_w(q);
	int bw = q->w - mw, tw = text_width(q->text, -1, font);
	int tx = x + (bw - tw) / 2 + (q->kind == G_CALL ? (small() ? 1 : 2) : 0) + (mw ? (small() ? 1 : 2) : 0);
	cv_text(c, tx, y + (q->h - font_h(font)) / 2, q->text, -1, font, INK);
	if (mw) {
		char m[16];
		marker_of(q, m, sizeof m);
		int in = q->kind == G_NUM || q->kind == G_INFIX ? q->h / 4 : 0;
		int mx = x + bw - in - (small() ? 1 : 2);
		cv_fill(c, mx, y + 2, 1, q->h - 4, 0x7c7c7c);
		cv_text(c, mx + (small() ? 2 : 4), y + (q->h - font_h(FONT_R)) / 2, m, -1, FONT_R,
			q->closed ? 0x990000 : 0x333333);
	}
}

void graph_draw(Canvas *c, Rect view, const Graph *g, int panx, int pany)
{
	Rect old = c->clip;
	cv_clip(c, view);
	cv_fill(c, view.x, view.y, view.w, view.h, PAPER);
	int ox = view.x + (small() ? 3 : 8) - panx, oy = view.y + (small() ? 3 : 8) - pany;
	/* the edges, then the nodes over them */
	for (int i = 0; i < g->n; i++) {
		const GNode *q = &g->v[i];
		if (!q->shown || q->closed || !q->nkids)
			continue;
		int px = ox + q->x + q->w, py = oy + q->y + q->h / 2, mx = px + col_gap() / 2;
		const GNode *a = &g->v[q->kid0], *b = &g->v[q->kid0 + q->nkids - 1];
		if (py < view.y - 4000 || px > view.x + view.w + 4000)
			continue;
		cv_fill(c, px, py, mx - px, 1, EDGE);
		int y0 = oy + a->y + a->h / 2, y1 = oy + b->y + b->h / 2;
		if (y0 > py)
			y0 = py;
		if (y1 < py)
			y1 = py;
		cv_fill(c, mx, y0, 1, y1 - y0 + 1, EDGE);
		for (int k = 0; k < q->nkids; k++) {
			const GNode *k2 = &g->v[q->kid0 + k];
			cv_fill(c, mx, oy + k2->y + k2->h / 2, ox + k2->x - mx, 1, EDGE);
		}
	}
	for (int i = 0; i < g->n; i++) {
		const GNode *q = &g->v[i];
		if (!q->shown)
			continue;
		int x = ox + q->x, y = oy + q->y;
		if (x > view.x + view.w || y > view.y + view.h || x + q->w < view.x || y + q->h < view.y)
			continue;
		draw_node(c, q, x, y);
	}
	c->clip = old;
}

int graph_hit(const Graph *g, Rect view, int panx, int pany, int x, int y, int *toggle)
{
	*toggle = 0;
	int ox = view.x + (small() ? 3 : 8) - panx, oy = view.y + (small() ? 3 : 8) - pany;
	for (int i = 0; i < g->n; i++) {
		const GNode *q = &g->v[i];
		if (q->shown && x >= ox + q->x && x < ox + q->x + q->w && y >= oy + q->y && y < oy + q->y + q->h) {
			int in = q->kind == G_NUM || q->kind == G_INFIX ? q->h / 4 : 0;
			*toggle = q->nkids && x >= ox + q->x + q->w - marker_w(q) - in - 2;
			return i;
		}
	}
	return -1;
}

int graph_toggle(Graph *g, int i)
{
	if (i < 0 || i >= g->n || !g->v[i].nkids)
		return 0;
	g->v[i].closed = !g->v[i].closed;
	/* opened: its children's own subtrees stay as they were */
	graph_layout(g);
	return 1;
}

/* the legend's items in rows across width W: each a sample shape and its name */
static int legend_rows(Canvas *c, Rect r, int draw)
{
	int h = node_h() - (small() ? 2 : 4), sw = small() ? 12 : 22, gap = small() ? 4 : 14;
	int x = r.x, y = r.y, rows = 1;
	for (int k = 0; k < G_NKIND; k++) {
		const char *nm = small() ? kshort[k] : kname[k];
		int w = sw + 3 + text_width(nm, -1, FONT_R);
		if (x > r.x && x + w > r.x + r.w)
			x = r.x, y += h + 2, rows++;
		if (draw) {
			shape(c, x, y, sw, h, k);
			cv_text(c, x + sw + 3, y + (h - font_h(FONT_R)) / 2, nm, -1, FONT_R, C_TEXT);
		}
		x += w + gap;
	}
	return rows * (h + 2);
}

int graph_legend(Canvas *c, Rect r) { return legend_rows(c, r, 1); }
int graph_legend_height(int w) { return legend_rows(NULL, (Rect){0, 0, w, 0}, 0); }
