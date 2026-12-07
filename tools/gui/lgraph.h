/* SPDX-License-Identifier: GPL-3.0-or-later
   lgraph.h: a Lisp form as a graph (the Viewer's Graph view, the ISA tab's behaviour): a tree laid out from the
   left, the form at the root, each list a node named by its head with its arguments to its right. Simple
   arithmetic, comparison and logic whose arguments are atoms, or are such forms already, become one node in
   infix ((+ 5 1) is "5 + 1"). Each kind of atom has its shape and colour (lgraph_legend). A graph too big for its
   room is not shrunk: deep subtrees start collapsed, a node opens or closes its subtree, and the view pans. */
#ifndef GUI_LGRAPH_H
#define GUI_LGRAPH_H

#include "draw.h"
#include "sexp.h"

enum {
	G_NUM,     /* a number: a hexagon, amber */
	G_SYM,     /* a symbol: a box, blue-grey */
	G_KEY,     /* a keyword: a box with cut corners, violet */
	G_STR,     /* a string or a character: a box with bars at its ends, green */
	G_SPECIAL, /* a special form or a macro (let, if, cond, defun, def...): a doubled box, red */
	G_CALL,    /* a function's call: a box with a band on its left, light blue */
	G_INFIX,   /* simple arithmetic, comparison or logic, in infix: a capsule, yellow */
	G_LIST,    /* a list that is data (bindings, a quoted list): brackets, grey */
	G_NKIND
};

typedef struct {
	int kind;
	char text[48];
	int parent, kid0, nkids; /* the children: kid0 .. kid0+nkids-1 */
	int depth;
	int closed;  /* its subtree not shown */
	int hidden;  /* the nodes under it */
	int x, y, w, h;
	int shown;   /* laid out this time */
	const Sx *sx;
} GNode;

typedef struct {
	GNode *v;
	int n, cap;
	int w, h; /* the laid-out picture's size */
} Graph;

/* the test of a head symbol (lower case) for a macro of the tree, beside the standard ones lgraph.c knows: the
   Viewer's (sexp.h's index of the tree's definitions); NULL: none */
void graph_macro_test(int (*is_macro)(const char *name));

/* the graph of FORM; subtrees closed from the depth at which more than ROWS rows of leaves would show (ROWS <= 0:
   none closed) */
void graph_build(Graph *g, const Sx *form, int rows);
void graph_free(Graph *g);
/* the positions again, after a subtree opened or closed */
void graph_layout(Graph *g);
/* the graph in VIEW, its picture's point (PANX, PANY) at VIEW's top left */
void graph_draw(Canvas *c, Rect view, const Graph *g, int panx, int pany);
/* the node at the screen's point (X, Y), or -1; *TOGGLE 1 on its marker ("-" or "+N": its subtree's switch) */
int graph_hit(const Graph *g, Rect view, int panx, int pany, int x, int y, int *toggle);
/* node I's subtree opened or closed: 1 if it has one */
int graph_toggle(Graph *g, int i);
/* the legend: a sample of each kind with its name, in rows across R; the height it took */
int graph_legend(Canvas *c, Rect r);
int graph_legend_height(int w);
const char *graph_kind_name(int kind);
const char *graph_kind_tip(int kind);

#endif
