/* SPDX-License-Identifier: GPL-3.0-or-later
   gui.c: xspe's kit builder (README.md): a window of plain Xlib in Motif's look, where a console and a mode are
   chosen, its components read, and its kit built without CMake, the commands and their output in the log; and
   the same without a window (--build, --list, --describe, --shot). The program is also the build's `cmake -P`
   and `cmake -E` (cmk.c), which the build's own commands call. */
#include "port.h"
#include "build.h"
#include "cmk.h"
#include "draw.h"
#include "mach.h"
#include "asmhl.h"
#include "voyager.h"
#include "board.h"
#include "sexp.h"
#include "lgraph.h"
#include "isa.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/time.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include "spawn.h"
#include <unistd.h>
#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <sys/sysctl.h>
#endif
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#endif

#include "plat.h"

#ifndef GUI_SRC
#define GUI_SRC ""
#endif

static const char *const mode_name[3] = {"hle", "mle", "lle"};
static const char *const mode_label[3] = {"HLE: hooks", "MLE: services", "LLE: hardware"};

/* ---- the program's own path, the build's CMAKE_COMMAND ---- */

static void self_path(const char *argv0, char *out, size_t size)
{
	out[0] = 0;
#if defined(__FreeBSD__) || defined(__DragonFly__)
	int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, -1};
	size_t n = size;
	if (sysctl(mib, 4, out, &n, NULL, 0) == 0 && out[0])
		return;
#elif defined(__linux__)
	ssize_t n = readlink("/proc/self/exe", out, size - 1);
	if (n > 0) {
		out[n] = 0;
		return;
	}
#elif defined(__APPLE__)
	uint32_t n = (uint32_t)size;
	char tmp[PATH_MAX];
	if (_NSGetExecutablePath(tmp, &n) == 0 && realpath(tmp, out))
		return;
#endif
	if (strchr(argv0, '/')) {
		if (!realpath(argv0, out))
			snprintf(out, size, "%s", argv0);
		return;
	}
	const char *path = getenv("PATH");
	char *p = xstrdup(path ? path : "/usr/bin:/bin");
	for (char *d = strtok(p, ":"); d; d = strtok(NULL, ":")) {
		char t[PATH_MAX];
		snprintf(t, sizeof t, "%s/%s", d, argv0);
		if (!access(t, X_OK) && realpath(t, out)) {
			free(p);
			return;
		}
	}
	free(p);
	snprintf(out, size, "%s", argv0);
}

static int is_tree(const char *dir)
{
	char p[PATH_MAX];
	snprintf(p, sizeof p, "%s/src/sys", dir);
	struct stat st;
	if (stat(p, &st) || !S_ISDIR(st.st_mode))
		return 0;
	snprintf(p, sizeof p, "%s/CMakeLists.txt", dir);
	return !access(p, R_OK);
}

/* the source tree when none is given: the working folder or one above it, else the tree the GUI was built in */
static void default_src(char *out, size_t size)
{
	char d[PATH_MAX];
	if (getcwd(d, sizeof d))
		for (;;) {
			if (is_tree(d)) {
				snprintf(out, size, "%s", d);
				return;
			}
			char *s = strrchr(d, '/');
			if (!s || s == d)
				break;
			*s = 0;
		}
	if (GUI_SRC[0] && is_tree(GUI_SRC)) {
		snprintf(out, size, "%s", GUI_SRC);
		return;
	}
	if (!getcwd(out, size))
		snprintf(out, size, ".");
}

static void default_out(const char *src, const char *machine, const char *mode, char *out, size_t size)
{
	snprintf(out, size, "%s/build-kit/%s.%s", src, machine, mode);
}

static int ncpu(void)
{
#ifdef _SC_NPROCESSORS_ONLN
	long n = sysconf(_SC_NPROCESSORS_ONLN);
	return n > 0 ? (int)n : 1;
#else
	return 1; /* DOS */
#endif
}

/* ---- widgets ---- */

typedef struct {
	Rect r;
	char buf[PATH_MAX];
	int len, cur, scroll;
} Field;

typedef struct {
	int line, off, len;
} Row;

/* a scrolled text pane or a list: lines kept as given, rows as they are shown */
typedef struct {
	Rect r;
	char **lines;
	uint32_t *cols;
	unsigned char *fonts;
	int n, cap;
	Row *rows;
	int nrows, rcap;
	int ncols, top, follow, sel, list, hl; /* hl: 1 assembly, 2 Lisp, in the highlighters' colours */
	int mark0, nmark; /* the lines mark0..mark0+nmark-1 on a tint (the Viewer's chosen form) */
} Pane;

typedef struct {
	Rect r;
	const char *label;
	const char *tip; /* the words a pointer that rests on it shows */
	int enabled, armed;
} Button;

enum { MAXROWS = 12 };

/* a scroll bar's width and the shadows' thickness: smaller on the 320x200 screen (draw_small) */
#define SB draw_sb()
#define BV draw_bevel()

static int line_h(const Pane *p) { return font_h(FONT_R) + (p->list ? 4 : 1); }
static Rect inner(const Pane *p) { return (Rect){p->r.x + BV, p->r.y + BV, p->r.w - 2 * BV - SB, p->r.h - 2 * BV}; }
static int visible(const Pane *p) { return (inner(p).h - 2 * BV) / line_h(p); }

static void row_add(Pane *p, int line, int off, int len)
{
	if (p->nrows == p->rcap) {
		p->rcap = p->rcap ? 2 * p->rcap : 256;
		p->rows = xrealloc(p->rows, (size_t)p->rcap * sizeof *p->rows);
	}
	p->rows[p->nrows++] = (Row){line, off, len};
}

/* line I as rows of ncols characters, broken at a space where one is near; at most MAXROWS rows, the last one
   saying how much is left out (the log file has all of it) */
static void wrap(Pane *p, int i)
{
	const char *s = p->lines[i];
	int n = (int)strlen(s), c = p->ncols > 8 ? p->ncols : 8;
	if (p->list || p->hl) {
		row_add(p, i, 0, n < c ? n : c);
		return;
	}
	int off = 0, rows = 0;
	do {
		int len = n - off;
		if (len > c) {
			len = c;
			for (int k = c; k > c / 2; k--)
				if (s[off + k] == ' ') {
					len = k + 1;
					break;
				}
		}
		if (++rows == MAXROWS && off + len < n) {
			row_add(p, i, off, -(n - off));
			return;
		}
		row_add(p, i, off, len);
		off += len;
	} while (off < n);
}

static void pane_rewrap(Pane *p)
{
	int nc = (inner(p).w - 8) / font_w(FONT_R);
	if (nc == p->ncols && p->nrows)
		return;
	int first = p->nrows && p->top < p->nrows ? p->rows[p->top].line : 0;
	p->ncols = nc;
	p->nrows = 0;
	for (int i = 0; i < p->n; i++)
		wrap(p, i);
	p->top = 0;
	while (p->top + 1 < p->nrows && p->rows[p->top].line < first)
		p->top++;
}

static void pane_clamp(Pane *p)
{
	int max = p->nrows - visible(p);
	if (p->follow || p->top > max)
		p->top = max;
	if (p->top < 0)
		p->top = 0;
}

static void pane_add(Pane *p, const char *s, uint32_t col, int font)
{
	if (p->n == p->cap) {
		p->cap = p->cap ? 2 * p->cap : 256;
		p->lines = xrealloc(p->lines, (size_t)p->cap * sizeof *p->lines);
		p->cols = xrealloc(p->cols, (size_t)p->cap * sizeof *p->cols);
		p->fonts = xrealloc(p->fonts, (size_t)p->cap);
	}
	p->lines[p->n] = xstrdup(s);
	p->cols[p->n] = col;
	p->fonts[p->n] = (unsigned char)font;
	p->n++;
	if (p->ncols)
		wrap(p, p->n - 1);
	pane_clamp(p);
}

static void pane_clear(Pane *p)
{
	for (int i = 0; i < p->n; i++)
		free(p->lines[i]);
	p->n = p->nrows = p->top = 0;
	p->sel = -1;
}

static void pane_text(Pane *p, const char *text)
{
	pane_clear(p);
	for (const char *s = text; s && *s;) {
		const char *e = strchr(s, '\n');
		size_t n = e ? (size_t)(e - s) : strlen(s);
		char *l = strndup(s, n);
		int heading = n && s[n - 1] == ':' && !strchr(l, ' ') ? 1 : (n && l[n - 1] == ':' && l[0] != ' ');
		pane_add(p, l, C_TEXT, p->n == 0 || heading ? FONT_B : FONT_R);
		free(l);
		s = e ? e + 1 : s + n;
	}
	p->top = 0;
}

/* the scroll bar's parts: the arrows, the trough and the slider */
static void sb_parts(const Pane *p, Rect *up, Rect *down, Rect *trough, Rect *slider)
{
	int x = p->r.x + p->r.w - BV - SB, y = p->r.y + BV, h = p->r.h - 2 * BV;
	*up = (Rect){x, y, SB, SB};
	*down = (Rect){x, y + h - SB, SB, SB};
	*trough = (Rect){x, y + SB, SB, h - 2 * SB};
	int vis = visible(p), n = p->nrows;
	int size = n <= vis ? trough->h : trough->h * vis / n;
	if (size < SB * 3 / 4)
		size = SB * 3 / 4;
	if (size > trough->h)
		size = trough->h;
	int pos = n <= vis ? 0 : (trough->h - size) * p->top / (n - vis);
	*slider = (Rect){x, trough->y + pos, SB, size};
}

static void hl_text(Canvas *c, int x, int y, const char *line, int off, int n, int lisp);

static void draw_pane(Canvas *c, Pane *p, int enabled)
{
	cv_shadow(c, p->r, BV, 0);
	Rect in = inner(p);
	cv_fill(c, in.x, in.y, in.w, in.h, C_FIELD);
	cv_clip(c, in);
	int lh = line_h(p), vis = visible(p);
	for (int k = 0; k < vis && p->top + k < p->nrows; k++) {
		Row rw = p->rows[p->top + k];
		int y = in.y + 2 + k * lh;
		uint32_t col = enabled ? p->cols[rw.line] : C_GREY;
		if (p->list && rw.line == p->sel) {
			cv_fill(c, in.x + 1, y, in.w - 2, lh, C_SELECT);
			col = C_SELTEXT;
		}
		int font = p->fonts[rw.line];
		if (p->nmark && rw.line >= p->mark0 && rw.line < p->mark0 + p->nmark && !(p->list && rw.line == p->sel))
			cv_fill(c, in.x + 1, y, in.w - 2, lh, 0xffffcc);
		if (p->hl) {
			hl_text(c, in.x + 4, y, p->lines[rw.line], rw.off, rw.len, p->hl == 2);
		} else if (rw.len < 0) {
			char more[64];
			int w = cv_text(c, in.x + 4, y + (p->list ? 2 : 0), p->lines[rw.line] + rw.off,
					p->ncols - 24 > 0 ? p->ncols - 24 : 1, font, col);
			snprintf(more, sizeof more, " [%d more]", -rw.len);
			cv_text(c, in.x + 4 + w, y, more, -1, FONT_R, C_GREY);
		} else {
			cv_text(c, in.x + 4, y + (p->list ? 2 : 0), p->lines[rw.line] + rw.off, rw.len, font, col);
		}
	}
	cv_noclip(c);
	Rect up, down, trough, slider;
	sb_parts(p, &up, &down, &trough, &slider);
	cv_fill(c, trough.x, trough.y, trough.w, trough.h, C_TROUGH);
	cv_fill(c, slider.x, slider.y, slider.w, slider.h, C_BG);
	cv_shadow(c, slider, BV, 1);
	cv_arrow(c, up, 0, 0);
	cv_arrow(c, down, 1, 0);
}

static void draw_button(Canvas *c, Button *b, int def)
{
	Rect r = b->r;
	if (def) {
		/* the default button's own sunken ring */
		cv_shadow(c, r, 1, 0);
		int d = BV + 1;
		r = (Rect){r.x + d, r.y + d, r.w - 2 * d, r.h - 2 * d};
	}
	cv_fill(c, r.x, r.y, r.w, r.h, b->armed ? C_TROUGH : C_BG);
	cv_shadow(c, r, BV, !b->armed);
	int tw = text_width(b->label, -1, FONT_B);
	cv_text(c, r.x + (r.w - tw) / 2 + b->armed, r.y + (r.h - font_h(FONT_B)) / 2 + b->armed, b->label, -1, FONT_B,
		b->enabled ? C_TEXT : C_GREY);
}

static void draw_field(Canvas *c, Field *f, int focus)
{
	cv_shadow(c, f->r, BV, 0);
	Rect in = {f->r.x + BV, f->r.y + BV, f->r.w - 2 * BV, f->r.h - 2 * BV};
	cv_fill(c, in.x, in.y, in.w, in.h, C_FIELD);
	int cw = font_w(FONT_R), ncols = (in.w - 8) / cw;
	if (f->cur < f->scroll)
		f->scroll = f->cur;
	if (f->cur > f->scroll + ncols)
		f->scroll = f->cur - ncols;
	cv_clip(c, in);
	int ty = in.y + (in.h - font_h(FONT_R)) / 2;
	cv_text(c, in.x + 4, ty, f->buf + f->scroll, f->len - f->scroll, FONT_R, C_TEXT);
	if (focus) {
		int x = in.x + 4 + (f->cur - f->scroll) * cw;
		cv_fill(c, x - 1, ty, 2, font_h(FONT_R), C_TEXT);
	}
	cv_noclip(c);
}

static int inside(Rect r, int x, int y) { return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h; }

/* ---- the Compiler Explorer's editor: lines of text, a cursor, the highlighter's colours ---- */

typedef struct {
	Rect r;
	char **l;
	int n, cap;
	int cy, cx, top, left;
} Editor;

static int ed_lh(void) { return font_h(FONT_R) + 1; }
static Rect ed_inner(const Editor *e) { return (Rect){e->r.x + BV, e->r.y + BV, e->r.w - 2 * BV, e->r.h - 2 * BV}; }
static int ed_rows(const Editor *e) { return (ed_inner(e).h - 2 * BV) / ed_lh(); }
static int ed_cols(const Editor *e) { return (ed_inner(e).w - 8) / font_w(FONT_R); }

static char *dupn(const char *s, size_t n)
{
	char *d = xmalloc(n + 1);
	memcpy(d, s, n);
	d[n] = 0;
	return d;
}

static void ed_insline(Editor *e, int at, const char *s, size_t n)
{
	if (e->n == e->cap) {
		e->cap = e->cap ? 2 * e->cap : 64;
		e->l = xrealloc(e->l, (size_t)e->cap * sizeof *e->l);
	}
	memmove(e->l + at + 1, e->l + at, (size_t)(e->n - at) * sizeof *e->l);
	e->l[at] = dupn(s, n);
	e->n++;
}

static void ed_delline(Editor *e, int at)
{
	free(e->l[at]);
	memmove(e->l + at, e->l + at + 1, (size_t)(e->n - at - 1) * sizeof *e->l);
	e->n--;
}

static void ed_set(Editor *e, const char *text)
{
	while (e->n)
		ed_delline(e, e->n - 1);
	const char *s = text;
	for (;;) {
		const char *nl = strchr(s, '\n');
		ed_insline(e, e->n, s, nl ? (size_t)(nl - s) : strlen(s));
		if (!nl || !nl[1])
			break;
		s = nl + 1;
	}
	e->cy = e->cx = e->top = e->left = 0;
}

static char *ed_text(const Editor *e)
{
	size_t n = 1;
	for (int i = 0; i < e->n; i++)
		n += strlen(e->l[i]) + 1;
	char *t = xmalloc(n), *p = t;
	for (int i = 0; i < e->n; i++) {
		size_t k = strlen(e->l[i]);
		memcpy(p, e->l[i], k);
		p += k;
		*p++ = '\n';
	}
	*p = 0;
	return t;
}

static void ed_show(Editor *e)
{
	if (e->cy < 0)
		e->cy = 0;
	if (e->cy >= e->n)
		e->cy = e->n - 1;
	int len = (int)strlen(e->l[e->cy]);
	if (e->cx > len)
		e->cx = len;
	if (e->cx < 0)
		e->cx = 0;
	int rows = ed_rows(e), cols = ed_cols(e);
	if (e->cy < e->top)
		e->top = e->cy;
	if (e->cy >= e->top + rows)
		e->top = e->cy - rows + 1;
	if (e->cx < e->left)
		e->left = e->cx;
	if (e->cx > e->left + cols - 1)
		e->left = e->cx - cols + 1;
}

static void ed_insert(Editor *e, const char *s, size_t n)
{
	char *l = e->l[e->cy];
	size_t len = strlen(l);
	char *m = xmalloc(len + n + 1);
	memcpy(m, l, (size_t)e->cx);
	memcpy(m + e->cx, s, n);
	memcpy(m + e->cx + n, l + e->cx, len - (size_t)e->cx + 1);
	free(l);
	e->l[e->cy] = m;
	e->cx += (int)n;
}

static void ed_key(Editor *e, int ks, const char *text, int n)
{
	char *l = e->l[e->cy];
	int len = (int)strlen(l);
	switch (ks) {
	case K_LEFT:
		if (e->cx > 0)
			e->cx--;
		else if (e->cy > 0)
			e->cy--, e->cx = (int)strlen(e->l[e->cy]);
		break;
	case K_RIGHT:
		if (e->cx < len)
			e->cx++;
		else if (e->cy + 1 < e->n)
			e->cy++, e->cx = 0;
		break;
	case K_UP: e->cy--; break;
	case K_DOWN: e->cy++; break;
	case K_PGUP: e->cy -= ed_rows(e); break;
	case K_PGDN: e->cy += ed_rows(e); break;
	case K_HOME: e->cx = 0; break;
	case K_END: e->cx = len; break;
	case K_BACKSPACE:
		if (e->cx > 0) {
			memmove(l + e->cx - 1, l + e->cx, (size_t)(len - e->cx + 1));
			e->cx--;
		} else if (e->cy > 0) {
			e->cy--;
			e->cx = (int)strlen(e->l[e->cy]);
			ed_insert(e, l, (size_t)len);
			e->cx -= len;
			ed_delline(e, e->cy + 1);
		}
		break;
	case K_DELETE:
		if (e->cx < len) {
			memmove(l + e->cx, l + e->cx + 1, (size_t)(len - e->cx));
		} else if (e->cy + 1 < e->n) {
			int cx = e->cx;
			ed_insert(e, e->l[e->cy + 1], strlen(e->l[e->cy + 1]));
			e->cx = cx;
			ed_delline(e, e->cy + 1);
		}
		break;
	case K_RETURN: {
		/* the new line takes the old one's indent */
		int ind = 0;
		while (l[ind] == ' ' || l[ind] == '\t')
			ind++;
		if (ind > e->cx)
			ind = e->cx;
		char *rest = dupn(l + e->cx, (size_t)(len - e->cx));
		l[e->cx] = 0;
		char *nl = xmalloc((size_t)ind + strlen(rest) + 1);
		memcpy(nl, l, (size_t)ind);
		strcpy(nl + ind, rest);
		free(rest);
		ed_insline(e, e->cy + 1, nl, strlen(nl));
		free(nl);
		e->cy++;
		e->cx = ind;
		break;
	}
	case K_TAB: {
		static const char sp[] = "        ";
		ed_insert(e, sp, (size_t)(8 - e->cx % 8));
		break;
	}
	default:
		for (int i = 0; i < n; i++)
			if ((unsigned char)text[i] >= 32 && text[i] != 127)
				ed_insert(e, text + i, 1);
		break;
	}
	ed_show(e);
}

static void ed_click(Editor *e, int x, int y)
{
	Rect in = ed_inner(e);
	e->cy = e->top + (y - in.y - 2) / ed_lh();
	if (e->cy >= e->n)
		e->cy = e->n - 1;
	e->cx = e->left + (x - in.x - 4 + font_w(FONT_R) / 2) / font_w(FONT_R);
	ed_show(e);
}

/* characters OFF to OFF+N of LINE at (x, y), in the highlighter's colours */
static void hl_text(Canvas *c, int x, int y, const char *line, int off, int n, int lisp)
{
	int len = (int)strlen(line);
	uint32_t *col = xmalloc((size_t)(len + 1) * sizeof *col);
	unsigned char *bold = xmalloc((size_t)len + 1);
	(lisp ? lisp_colour : asm_colour)(line, len, col, bold);
	int w = font_w(FONT_R);
	for (int i = off; i < off + n && i < len; i++)
		cv_text(c, x + (i - off) * w, y, line + i, 1, bold[i] ? FONT_B : FONT_R, col[i]);
	free(col);
	free(bold);
}

static void draw_editor(Canvas *c, Editor *e, int focus)
{
	cv_shadow(c, e->r, BV, 0);
	Rect in = ed_inner(e);
	cv_fill(c, in.x, in.y, in.w, in.h, 0xe6e6e6);
	cv_clip(c, in);
	int rows = ed_rows(e), cols = ed_cols(e), w = font_w(FONT_R);
	for (int k = 0; k < rows && e->top + k < e->n; k++) {
		const char *l = e->l[e->top + k];
		int len = (int)strlen(l);
		if (len > e->left)
			hl_text(c, in.x + 4, in.y + 2 + k * ed_lh(), l, e->left, cols + 1, 0);
	}
	if (focus && e->cy >= e->top && e->cy < e->top + rows)
		cv_fill(c, in.x + 4 + (e->cx - e->left) * w - 1, in.y + 2 + (e->cy - e->top) * ed_lh(), 2, font_h(FONT_R),
			C_TEXT);
	cv_noclip(c);
}

/* ---- the application ---- */

/* the notebook's tabs, and the Kit manager's own: short words, a tooltip saying more */
enum { TAB_WELCOME, TAB_KITS, TAB_BOARD, TAB_EXPLORE, TAB_VIEW, TAB_ISA, NTABS };
static const char *const tab_name[NTABS] = {"Home", "Kits", "Board", "Explore", "Viewer", "ISA"};
static const char *const tab_tip[NTABS] = {
	"Welcome: the source tree and the build folder",
	"Kit manager: choose a console, configure it, read about it, build its kit",
	"Board: the console's parts; choose one to read its Lisp in the Viewer",
	"Compiler Explorer: a built kit's host code for guest assembly",
	"Viewer: the console's Lisp files, as text or as a graph of a form",
	"ISA: each ISA's instructions, their encodings and their behaviour, read from src/isa"};
enum { SUB_CONF, SUB_DESC, SUB_LOG, NSUB };
static const char *const sub_name[NSUB] = {"Config", "Info", "Log"};
static const char *const sub_tip[NSUB] = {"Configuration: the mode and the Vulkan limits",
					  "Description: the console's parts, areas and switches, read from the tree",
					  "Log: the build's commands and their output"};
static const char *const mode_tip[3] = {"HLE: the game's SDK hooked", "MLE: the kernel and its services",
					"LLE: the hardware modelled, under the console's own firmware"};
static const char *const vk_tip[2] = {"spec: the Vulkan specification's minimums",
				      "device: this machine's limits, from vulkaninfo"};

typedef struct {
	Canvas cv;
	char self[PATH_MAX];
	int tab;
	Rect tabs[NTABS], page;
	/* Welcome */
	Rect f_voy, voy, f_tree;
	Pane wel;
	double angle;
	Field src, out;
	int out_edited;
	Field *focus;
	int ed_focus;
	Button b_rescan;
	/* Kit manager */
	MachInfo *machs;
	int nmach, cur, mode, vkdev, jobs;
	int modes_ok[3];
	Rect f_console, f_mode, f_comp, f_log, radio[3], vkradio[2], subtabs[NSUB], subpage, facts;
	Pane list, comp, log;
	Button b_build, b_stop, b_clear;
	/* Compiler Explorer */
	Rect f_kits, f_in, f_xout;
	Pane kits, xout;
	Editor ed;
	Button b_translate, b_refresh;
	char **kitpaths;
	char (*kitmach)[64]; /* "machine mode", from the name or the CMakeCache.txt beside it */
	int nkits, kitsel;
	pid_t xpid;
	int xfd;
	char *xbuf;
	size_t xn, xcap;
	char xfile[64];
	/* the small screen's own parts: the option menus of the console and of the kit, the list each pops up
	   (popup: a->list or a->kits, drawn over the page), and the switch between Components and Log (view) */
	Button b_console, b_kit;
	MachParts parts; /* the chosen machine's board (board.c) */
	Rect f_board, boardr, hits[256];
	/* Viewer: the console's Lisp files (vfiles, its option menu b_file) and the one shown */
	Pane vfiles, vtext;
	Button b_file;
	char file_label[192];
	char (*vpaths)[160];
	int nvpaths;
	/* the file's Lisp read (sexp.h): its top-level forms (vforms, the option menu b_form), the one chosen (vform,
	   -1: none), shown as text or as a graph (vgraph, lgraph.h) panned to (panx, pany), and the places the
	   definitions followed came from (hist) */
	SxFile *vsx;
	char vrel[160];
	Pane vforms;
	Button b_form, b_vmode, b_back;
	char form_label[160];
	int vform, vgraph, panx, pany, gdrag, gdx, gdy;
	Graph graph;
	Rect gview, glegend;
	struct {
		char rel[160];
		int form, graph;
	} hist[32];
	int nhist;
	/* the ISA tab (isa.c): the ISAs of src/isa (their option menu b_isa, its list isalist), the one read (isa),
	   its contents (toc: files, sections, entries; tocmap: a line's entry or -1; on the small screen the option
	   menu b_entry), the entry chosen (ientry): its encoding drawn in encr, its behaviour as a graph (igraph) or
	   as text (itext), imode choosing (the small screen: 0 the encoding, 1 the graph, 2 the text) */
	char (*isanames)[32];
	int nisas, isacur, ientry, imode, *tocmap;
	Isa isa;
	Pane isalist, toc, itext;
	Button b_isa, b_entry, b_imode;
	char isa_label[128], entry_label[128], isatip[1400];
	Rect f_toc, f_enc, encr, infor, ibox, ilegend;
	Rect fhit[160];
	EncPart fpart[160];
	int nfhit;
	Graph igraph;
	int ipanx, ipany;
	Rect iview;
	/* the tooltip: the pointer, when it last moved, and whether the tip shows */
	int mx, my, tipon;
	double moved;
	char tipbuf[256];
	char console_label[96], kit_label[96];
	Pane *popup;
	Rect f_popup;
	int view;
	const unsigned char *font8; /* the screen's own 8x8 font (DOS), or NULL */
	/* every tab */
	Button b_quit;
	Button *pressed;
	char kit[256], status[512];
	pid_t pid;
	int fd, npart;
	char part[16384];
	FILE *logf;
	Pane *drag;
	int drag_dy, quit;
} App;

static void field_set(Field *f, const char *s)
{
	snprintf(f->buf, sizeof f->buf, "%s", s);
	f->len = (int)strlen(f->buf);
	f->cur = f->len;
	f->scroll = 0;
}

static Rect frame_inside(Rect f)
{
	int fb = font_h(FONT_B);
	if (draw_is_small())
		return (Rect){f.x + 3, f.y + fb + 1, f.w - 6, f.h - fb - 4};
	return (Rect){f.x + 8, f.y + fb + 4, f.w - 16, f.h - fb - 12};
}

/* a mode's radio's words: shorter on the small screen */
static const char *mode_text(int i)
{
	static const char *const short_name[3] = {"HLE", "MLE", "LLE"};
	return draw_is_small() ? short_name[i] : mode_label[i];
}
static const char *vk_text(int i) { return i ? (draw_is_small() ? "dev" : "device") : "spec"; }

static int bw(const Button *b, int def);

/* the Kit manager, the same on both screens: the console's option menu, the sub-tabs (Config, Info, Log) and
   their page, the buttons under it */
static void layout_kits(App *a, Rect P, int bh, int g)
{
	int small = draw_is_small(), fb = font_h(FONT_B), fh = font_h(FONT_R);
	int lw = text_width("Console:", -1, FONT_B) + 6;
	a->b_console.r = (Rect){P.x + lw, P.y, P.w - lw, bh};
	a->list.r = (Rect){P.x + lw + BV, P.y + bh, P.w - lw - 2 * BV, P.h - bh - BV};
	int y = P.y + bh + g, tx = P.x + (small ? 2 : 6);
	for (int i = 0; i < NSUB; i++) {
		int w = text_width(sub_name[i], -1, FONT_B) + (small ? 10 : 24);
		a->subtabs[i] = (Rect){tx, y, w, bh};
		tx += w + 1;
	}
	y += bh;
	int kby = P.y + P.h - bh - (small ? 0 : 6), x = P.x;
	a->subpage = (Rect){P.x, y, P.w, kby - g - y};
	int in = small ? 4 : 10;
	Rect S = {a->subpage.x + in, a->subpage.y + in, a->subpage.w - 2 * in, a->subpage.h - 2 * in};
	/* Config: the modes, then the Vulkan limits, each under its heading */
	int ry = S.y + fb + (small ? 2 : 6), rh = small ? bh : bh + 2;
	for (int i = 0; i < 3; i++) {
		a->radio[i] = (Rect){S.x + (small ? 4 : 12), ry, 16 + 14 + text_width(mode_text(i), -1, FONT_R), rh};
		ry += rh;
	}
	ry += fb + (small ? 4 : 12);
	for (int i = 0; i < 2; i++) {
		a->vkradio[i] = (Rect){S.x + (small ? 4 : 12), ry, 16 + 14 + text_width(vk_text(i), -1, FONT_R), rh};
		ry += rh;
	}
	/* Info: the quick facts, then the description */
	a->facts = (Rect){S.x, S.y, S.w, 4 * (fh + 2) + 6};
	a->comp.r = (Rect){S.x, a->facts.y + a->facts.h + g, S.w, S.y + S.h - (a->facts.y + a->facts.h + g)};
	a->log.r = S;
	Button *row[3] = {&a->b_build, &a->b_stop, &a->b_clear};
	a->b_stop.r = (Rect){0, 0, 0, 0};
	for (int i = 0; i < 3; i++) {
#ifdef __DJGPP__
		/* DOS: no Stop, as the window waits while spawnvp runs a command (spawn.c) */
		if (row[i] == &a->b_stop)
			continue;
#endif
		int w = bw(row[i], i == 0) + (small ? 0 : 16);
		row[i]->r = (Rect){x, kby, w, bh};
		x += w + (small ? 2 : 8);
	}
}

/* the Board tab: the drawing, a line over it; the Viewer: the file's option menu, the file */
static void layout_board_view(App *a, Rect P, int bh, int g)
{
	int fh = font_h(FONT_R);
	a->boardr = (Rect){P.x, P.y + fh + g, P.w, P.h - fh - g};
	int small = draw_is_small(), lw = text_width("Form:", -1, FONT_B) + 6;
	a->b_file.r = (Rect){P.x + lw, P.y, P.w - lw, bh};
	a->vfiles.r = (Rect){P.x + lw + BV, P.y + bh, P.w - lw - 2 * BV, P.h - bh - BV};
	/* the form: its option menu, the text/graph switch, Back */
	int y2 = P.y + bh + (small ? 2 : 4);
	int mw = text_width("Graph", -1, FONT_B) + 8 + (small ? 0 : 16), kw = bw(&a->b_back, 0) + (small ? 0 : 16);
	a->b_back.r = (Rect){P.x + P.w - kw, y2, kw, bh};
	a->b_vmode.r = (Rect){a->b_back.r.x - (small ? 2 : 6) - mw, y2, mw, bh};
	a->b_form.r = (Rect){P.x + lw, y2, a->b_vmode.r.x - (small ? 2 : 8) - P.x - lw, bh};
	a->vforms.r = (Rect){P.x + lw + BV, y2 + bh, P.w - lw - 2 * BV, P.y + P.h - y2 - bh - BV};
	int ty = y2 + bh + g;
	a->vtext.r = (Rect){P.x, ty, P.w, P.y + P.h - ty};
	int lh = graph_legend_height(P.w - 2 * BV - 8);
	a->gview = (Rect){P.x + BV, ty + BV, P.w - 2 * BV, P.y + P.h - ty - 2 * BV - lh - (small ? 3 : 8)};
	a->glegend = (Rect){P.x + BV + 4, a->gview.y + a->gview.h + (small ? 2 : 4), P.w - 2 * BV - 8, lh};
}

/* the small screen's own UI (DOS's 320x200, or an X11 window as small): 8x8 letters, margins of a few dots,
   shorter words, option menus in place of the lists, one pane at a time */
/* a button's width for its words on the small screen; DEF: the default one, with its ring */
static int bw(const Button *b, int def) { return text_width(b->label, -1, FONT_B) + 8 + (def ? 2 * (BV + 1) : 0); }

static void isa_geometry(App *a, Rect P, int bh, int g);

static void layout_small(App *a)
{
	int W = a->cv.w, H = a->cv.h, m = 2, bh = 12, fb = font_h(FONT_B), g = 3;
	int tx = m + 2;
	for (int i = 0; i < NTABS; i++) {
		int w = text_width(tab_name[i], -1, FONT_B) + 8;
		a->tabs[i] = (Rect){tx, m, w, bh};
		tx += w + 1;
	}
	int by = H - m - bh;
	a->b_quit.r = (Rect){W - m - bw(&a->b_quit, 0), by, bw(&a->b_quit, 0), bh};
	a->page = (Rect){m, m + bh, W - 2 * m, by - 2 - (m + bh)};
	Rect P = {a->page.x + g, a->page.y + g, a->page.w - 2 * g, a->page.h - 2 * g};

	/* Welcome */
	int vw = P.w * 9 / 20;
	a->f_voy = (Rect){P.x, P.y, vw, P.h};
	Rect vi = frame_inside(a->f_voy);
	a->voy = (Rect){vi.x + 1, vi.y + 1, vi.w - 2, vi.h - 2};
	int rx = P.x + vw + g, rw = P.x + P.w - rx;
	int treeh = fb + 2 * (fb + bh + 3) + 3;
	a->f_tree = (Rect){rx, P.y + P.h - treeh, rw, treeh};
	a->wel.r = (Rect){rx, P.y, rw, P.h - treeh - g};
	int fx = rx + 3, fw = rw - 6, fy = a->f_tree.y + fb + 1;
	int rsw = bw(&a->b_rescan, 0);
	a->src.r = (Rect){fx, fy + fb + 1, fw - rsw - 2, bh};
	a->b_rescan.r = (Rect){fx + fw - rsw, fy + fb + 1, rsw, bh};
	a->out.r = (Rect){fx, fy + 2 * fb + bh + 5, fw, bh};

	layout_kits(a, P, bh, g);
	layout_board_view(a, P, bh, g);
	isa_geometry(a, P, bh, g);
	int y, lw;

	/* Compiler Explorer: the kit an option menu as the console is; the guest's assembly above, the host's under
	   it, both the page's width; the buttons at the bottom */
	y = P.y, lw = text_width("Kit:", -1, FONT_B) + 4;
	a->b_kit.r = (Rect){P.x + lw, y, P.w - lw, bh};
	a->kits.r = (Rect){P.x + lw + BV, y + bh, P.w - lw - 2 * BV, P.y + P.h - y - bh - BV};
	y += bh + g;
	int eh = P.y + P.h - bh - g - y, ih = (eh - g) * 2 / 5;
	a->f_in = (Rect){P.x, y, P.w, ih};
	a->f_xout = (Rect){P.x, y + ih + g, P.w, eh - ih - g};
	a->ed.r = frame_inside(a->f_in);
	a->xout.r = frame_inside(a->f_xout);
	a->b_refresh.r = (Rect){P.x, P.y + P.h - bh, bw(&a->b_refresh, 0), bh};
	a->b_translate.r = (Rect){P.x + P.w - bw(&a->b_translate, 1), P.y + P.h - bh, bw(&a->b_translate, 1), bh};
}

static void layout(App *a)
{
	if (draw_is_small()) {
		layout_small(a);
		goto panes;
	}
	int W = a->cv.w, H = a->cv.h, m = 8, bh = font_h(FONT_R) + 12, fb = font_h(FONT_B);
	/* the notebook: its tabs, its page, and the row under it */
	int tx = m + 4;
	for (int i = 0; i < NTABS; i++) {
		int w = text_width(tab_name[i], -1, FONT_B) + 32;
		a->tabs[i] = (Rect){tx, m, w, bh + 2};
		tx += w + 2;
	}
	int by = H - m - bh;
	a->b_quit.r = (Rect){W - m - 80, by, 80, bh};
	a->page = (Rect){m, m + bh + 2, W - 2 * m, by - 8 - (m + bh + 2)};
	Rect P = {a->page.x + 10, a->page.y + 10, a->page.w - 20, a->page.h - 20};

	/* Welcome: the spacecraft on the left, the words and the tree on the right */
	int vw = P.w * 11 / 20;
	a->f_voy = (Rect){P.x, P.y, vw, P.h};
	Rect vi = frame_inside(a->f_voy);
	a->voy = (Rect){vi.x + 2, vi.y + 2, vi.w - 4, vi.h - 4};
	int rx = P.x + vw + 10, rw = P.x + P.w - rx;
	int treeh = fb + 3 * (bh + 6) + fb + 30;
	a->f_tree = (Rect){rx, P.y + P.h - treeh, rw, treeh};
	a->wel.r = (Rect){rx, P.y, rw, P.h - treeh - 8};
	int fy = a->f_tree.y + fb + 8, fx = rx + 12, fw = rw - 24;
	a->src.r = (Rect){fx, fy + fb + 2, fw - 96 - 8, bh};
	a->b_rescan.r = (Rect){fx + fw - 96, fy + fb + 2, 96, bh};
	a->out.r = (Rect){fx, fy + 2 * fb + bh + 14, fw, bh};

	layout_kits(a, P, bh, 8);
	layout_board_view(a, P, bh, 8);
	isa_geometry(a, P, bh, 8);

	/* Compiler Explorer: the kits on the left; on the right the guest's assembly, the host's under it */
	int ew = P.w / 4 < 300 ? P.w / 4 : 300;
	a->f_kits = (Rect){P.x, P.y, ew, P.h - bh - 14};
	a->kits.r = frame_inside(a->f_kits);
	a->b_refresh.r = (Rect){P.x, P.y + P.h - bh - 6, 96, bh};
	a->b_translate.r = (Rect){P.x + ew + m, P.y + P.h - bh - 9, 120, bh + 6};
	/* the guest's assembly above, the host's below it */
	int ix = P.x + ew + m, iw = P.x + P.w - ix, ih = (P.h - bh - 14 - 6) * 2 / 5;
	a->f_in = (Rect){ix, P.y, iw, ih};
	a->f_xout = (Rect){ix, P.y + ih + 6, iw, P.h - bh - 14 - ih - 6};
	a->ed.r = frame_inside(a->f_in);
	a->xout.r = frame_inside(a->f_xout);

panes:;
	Pane *pp[] = {&a->wel, &a->list, &a->comp, &a->log, &a->kits, &a->xout, &a->vfiles, &a->vtext, &a->vforms, &a->isalist, &a->toc, &a->itext};
	for (size_t i = 0; i < sizeof pp / sizeof *pp; i++) {
		pane_rewrap(pp[i]);
		pane_clamp(pp[i]);
	}
	ed_show(&a->ed);
}

static void draw_radio(Canvas *c, Rect r, const char *label, int set, int enabled)
{
	int fh = font_h(FONT_R);
	int ds = draw_is_small() ? 8 : 14;
	cv_diamond(c, r.x + ds / 2 + 1, r.y + r.h / 2, ds, set, enabled);
	cv_text(c, r.x + ds + 8, r.y + (r.h - fh) / 2, label, -1, FONT_R, enabled ? C_TEXT : C_GREY);
}

/* the notebook's tabs: the chosen one raised and joined to the page, the others lower behind it */
static void draw_strip(Canvas *c, const Rect *tabs, const char *const *names, int n, int cur, Rect page);

static void draw_tabs(App *a) { draw_strip(&a->cv, a->tabs, tab_name, NTABS, a->tab, a->page); }

static void draw_welcome(App *a)
{
	Canvas *c = &a->cv;
	cv_frame(c, a->f_voy, "Voyager 1");
	cv_shadow(c, (Rect){a->voy.x - BV, a->voy.y - BV, a->voy.w + 2 * BV, a->voy.h + 2 * BV}, BV, 0);
	voyager_draw(c, a->voy, a->angle);
	draw_pane(c, &a->wel, 1);
	cv_frame(c, a->f_tree, "The tree");
	int fb = font_h(FONT_B);
	int small = draw_is_small(), d = small ? 1 : 2;
	cv_text(c, a->src.r.x, a->src.r.y - fb - d,
		small ? "Source tree:" : "Source tree (xspe's sources, read for every build):", -1, FONT_B, C_TEXT);
	cv_text(c, a->out.r.x, a->out.r.y - fb - d, small ? "Build folder:" : "Build folder (where the kit is made):",
		-1, FONT_B, C_TEXT);
	draw_field(c, &a->src, a->focus == &a->src);
	draw_field(c, &a->out, a->focus == &a->out);
	a->b_rescan.enabled = a->pid == 0;
	draw_button(c, &a->b_rescan, 0);
}

/* a Motif option menu: a raised button with the choice in it and the small raised bar at its right */
static void draw_option(Canvas *c, Button *b)
{
	Rect r = b->r;
	cv_fill(c, r.x, r.y, r.w, r.h, b->armed ? C_TROUGH : C_BG);
	cv_shadow(c, r, BV, !b->armed);
	Rect bar = {r.x + r.w - 14, r.y + (r.h - 4) / 2, 10, 4};
	cv_shadow(c, bar, 1, 1);
	cv_clip(c, (Rect){r.x + BV, r.y, bar.x - 4 - r.x - BV, r.h});
	cv_text(c, r.x + 4, r.y + (r.h - font_h(FONT_R)) / 2, b->label, -1, FONT_R, b->enabled ? C_TEXT : C_GREY);
	cv_noclip(c);
}

/* a label beside the control at R, on its line */
static void draw_label(Canvas *c, Rect r, const char *s)
{
	cv_text(c, r.x - text_width(s, -1, FONT_B) - 4, r.y + (r.h - font_h(FONT_B)) / 2, s, -1, FONT_B, C_TEXT);
}

static void draw_explore_small(App *a)
{
	Canvas *c = &a->cv;
	if (a->kitsel >= 0 && a->kitsel < a->kits.n)
		snprintf(a->kit_label, sizeof a->kit_label, "%s", a->kits.lines[a->kitsel]);
	else
		snprintf(a->kit_label, sizeof a->kit_label, "(no kit built)");
	a->b_kit.enabled = a->xpid == 0 && a->nkits > 0;
	draw_label(c, a->b_kit.r, "Kit:");
	draw_option(c, &a->b_kit);
	cv_frame(c, a->f_in, "Guest (in)");
	cv_frame(c, a->f_xout, "Host (out)");
	draw_editor(c, &a->ed, a->ed_focus);
	draw_pane(c, &a->xout, 1);
	a->b_refresh.enabled = a->xpid == 0;
	a->b_translate.enabled = a->xpid == 0 && a->kitsel >= 0;
	draw_button(c, &a->b_refresh, 0);
	draw_button(c, &a->b_translate, 1);
}

/* the option menu's list, popped up over the page: a raised shell around the list */
static void draw_popup(App *a)
{
	Pane *p = a->popup;
	Rect sh = {p->r.x - BV, p->r.y - BV, p->r.w + 2 * BV, p->r.h + 2 * BV};
	cv_fill(&a->cv, sh.x, sh.y, sh.w, sh.h, C_BG);
	cv_shadow(&a->cv, sh, BV, 1);
	draw_pane(&a->cv, p, 1);
}

/* a notebook's tab strip: tab CUR raised and joined to PAGE, the others lower behind it */
static void draw_strip(Canvas *c, const Rect *tabs, const char *const *names, int n, int cur, Rect page)
{
	cv_fill(c, page.x, page.y, page.w, page.h, C_BG);
	cv_shadow(c, page, BV, 1);
	int t2 = BV, lift = draw_is_small() ? 2 : 3;
	for (int i = 0; i < n; i++) {
		Rect t = tabs[i];
		int on = i == cur;
		if (!on)
			t = (Rect){t.x, t.y + lift, t.w, t.h - lift};
		cv_fill(c, t.x, t.y, t.w, t.h + (on ? t2 : 0), on ? C_BG : 0xb4b4b4);
		cv_fill(c, t.x, t.y, t.w - 1, t2, C_TOP);
		cv_fill(c, t.x, t.y, t2, t.h + (on ? t2 : 0), C_TOP);
		cv_fill(c, t.x + t.w - t2, t.y + 1, t2, t.h - 1 + (on ? t2 : 0), C_BOTTOM);
		int tw = text_width(names[i], -1, FONT_B);
		cv_text(c, t.x + (t.w - tw) / 2, t.y + (t.h - font_h(FONT_B)) / 2 + 1, names[i], -1, FONT_B,
			on ? C_TEXT : 0x303030);
	}
}

static void draw_kits(App *a)
{
	Canvas *c = &a->cv;
	int fb = font_h(FONT_B), fh = font_h(FONT_R), small = draw_is_small();
	if (a->cur >= 0)
		snprintf(a->console_label, sizeof a->console_label, "%s - %s", a->machs[a->cur].name,
			 a->machs[a->cur].title);
	else
		snprintf(a->console_label, sizeof a->console_label, "(no console)");
	a->b_console.enabled = a->pid == 0;
	draw_label(c, a->b_console.r, "Console:");
	draw_option(c, &a->b_console);
	draw_strip(c, a->subtabs, sub_name, NSUB, a->view, a->subpage);
	Rect S = a->log.r;
	if (a->view == SUB_CONF) {
		cv_text(c, S.x, S.y, "Mode", -1, FONT_B, C_TEXT);
		for (int i = 0; i < 3; i++) {
			draw_radio(c, a->radio[i], mode_text(i), a->mode == i, a->modes_ok[i] && a->pid == 0);
			if (!small) /* the words a tooltip gives on the small screen */
				cv_text(c, a->radio[i].x + a->radio[i].w + 12, a->radio[i].y + (a->radio[i].h - fh) / 2,
					strchr(mode_tip[i], ':') + 2, -1, FONT_R, C_GREY);
		}
		cv_text(c, S.x, a->vkradio[0].y - fb - (small ? 2 : 6), "Vulkan limits", -1, FONT_B, C_TEXT);
		for (int i = 0; i < 2; i++) {
			draw_radio(c, a->vkradio[i], vk_text(i), a->vkdev == i, a->pid == 0);
			if (!small)
				cv_text(c, a->vkradio[i].x + a->vkradio[i].w + 12,
					a->vkradio[i].y + (a->vkradio[i].h - fh) / 2, strchr(vk_tip[i], ':') + 2, -1, FONT_R,
					C_GREY);
		}
	} else if (a->view == SUB_DESC) {
		/* the quick facts: the kit, the main CPU, the processors, the devices */
		Rect f = a->facts;
		cv_fill(c, f.x, f.y, f.w, f.h, C_FIELD);
		cv_shadow(c, f, BV, 0);
		char procs[192] = "", devs[64], cpu[32] = "";
		int nd = 0, non = 0;
		for (int i = 0; i < a->parts.n; i++) {
			const MachPart *q = &a->parts.v[i];
			if (q->kind == PART_CPU)
				snprintf(cpu, sizeof cpu, "%s", q->name);
			if (q->kind == PART_CPU || q->kind == PART_COPRO) {
				size_t l = strlen(procs);
				snprintf(procs + l, sizeof procs - l, "%s%s", l ? " " : "", q->name);
			} else {
				nd++, non += q->on;
			}
		}
		if (non == nd)
			snprintf(devs, sizeof devs, "%d", nd);
		else
			snprintf(devs, sizeof devs, "%d, %d in this mode", nd, non);
		const char *key[4] = {"Kit", "CPU", "Processors", "Parts"}, *val[4] = {a->kit, cpu, procs, devs};
		int kw = text_width("Processors ", -1, FONT_B);
		cv_clip(c, (Rect){f.x + BV, f.y + BV, f.w - 2 * BV, f.h - 2 * BV});
		for (int i = 0; i < 4; i++) {
			int ty = f.y + 3 + i * (fh + 2);
			cv_text(c, f.x + 6, ty, key[i], -1, FONT_B, C_TEXT);
			cv_text(c, f.x + 6 + kw, ty, val[i], -1, FONT_R, C_TEXT);
		}
		cv_noclip(c);
		draw_pane(c, &a->comp, 1);
	} else {
		draw_pane(c, &a->log, 1);
	}
	a->b_build.enabled = a->pid == 0 && a->cur >= 0 && !a->machs[a->cur].refused[0] && a->modes_ok[a->mode];
	a->b_stop.enabled = a->pid != 0;
	a->b_clear.enabled = 1;
	draw_button(c, &a->b_build, 1);
	if (a->b_stop.r.w)
		draw_button(c, &a->b_stop, 0);
	draw_button(c, &a->b_clear, 0);
	int sx = a->b_clear.r.x + a->b_clear.r.w + (small ? 4 : 12);
	cv_clip(c, (Rect){sx, a->b_clear.r.y, a->page.x + a->page.w - 4 - sx, a->b_clear.r.h});
	cv_text(c, sx, a->b_clear.r.y + (a->b_clear.r.h - fb) / 2, a->kit, -1, FONT_B, C_TEXT);
	cv_noclip(c);
}

static void draw_board(App *a)
{
	Canvas *c = &a->cv;
	char line[160];
	snprintf(line, sizeof line, "%s%s", a->cur >= 0 ? a->machs[a->cur].title : "",
		 draw_is_small() ? "" : ": choose a part to read its Lisp in the Viewer");
	cv_clip(c, (Rect){a->boardr.x, a->page.y, a->boardr.w, a->boardr.y - a->page.y});
	cv_text(c, a->boardr.x, a->boardr.y - font_h(FONT_R) - 3, line, -1, FONT_B, C_TEXT);
	cv_noclip(c);
	Rect r = a->boardr;
	cv_shadow(c, r, BV, 0);
	board_draw(c, (Rect){r.x + BV, r.y + BV, r.w - 2 * BV, r.h - 2 * BV}, &a->parts,
		   a->parts.n <= 256 ? a->hits : NULL);
}

/* a graph in its sunken box R: the graph in VIEW, the legend in LEG */
static void draw_graph_box(Canvas *c, Rect r, Rect view, Rect leg, const Graph *g, int panx, int pany)
{
	cv_shadow(c, r, BV, 0);
	cv_fill(c, r.x + BV, r.y + BV, r.w - 2 * BV, r.h - 2 * BV, C_FIELD);
	graph_draw(c, view, g, panx, pany);
	cv_fill(c, view.x, view.y + view.h, view.w, 1, C_BOTTOM);
	graph_legend(c, leg);
}

static void draw_isa(App *a);

static void draw_view(App *a)
{
	Canvas *c = &a->cv;
	a->b_file.enabled = a->vfiles.n > 0;
	draw_label(c, a->b_file.r, "File:");
	draw_option(c, &a->b_file);
	a->b_form.enabled = a->vforms.n > 0;
	draw_label(c, a->b_form.r, "Form:");
	draw_option(c, &a->b_form);
	a->b_vmode.label = a->vgraph ? "Text" : "Graph";
	a->b_vmode.enabled = a->vform >= 0;
	a->b_back.enabled = a->nhist > 0;
	draw_button(c, &a->b_vmode, 0);
	draw_button(c, &a->b_back, 0);
	if (a->vgraph && a->vform >= 0)
		draw_graph_box(c, a->vtext.r, a->gview, a->glegend, &a->graph, a->panx, a->pany);
	else
		draw_pane(c, &a->vtext, 1);
}

static void draw_explore(App *a)
{
	Canvas *c = &a->cv;
	if (draw_is_small()) {
		draw_explore_small(a);
		return;
	}
	char title[64];
	snprintf(title, sizeof title, "Kits built (%d)", a->nkits);
	cv_frame(c, a->f_kits, title);
	cv_frame(c, a->f_in, "Guest assembly (in)");
	cv_frame(c, a->f_xout, "Host assembly (out)");
	draw_pane(c, &a->kits, a->xpid == 0);
	draw_editor(c, &a->ed, a->ed_focus);
	draw_pane(c, &a->xout, 1);
	a->b_refresh.enabled = a->xpid == 0;
	a->b_translate.enabled = a->xpid == 0 && a->kitsel >= 0;
	draw_button(c, &a->b_refresh, 0);
	draw_button(c, &a->b_translate, 1);
}

static const IsaEntry *cur_entry(const App *a);

/* a graph node's tooltip: its kind, and what choosing it does */
static const char *node_tip(App *a, const Graph *g, Rect view, int panx, int pany, int x, int y)
{
	int tog, i = graph_hit(g, view, panx, pany, x, y, &tog);
	if (i < 0)
		return NULL;
	const GNode *q = &g->v[i];
	const char *what = (q->kind == G_SYM || q->kind == G_CALL) && !tog ? "choose it to go to its definition"
			 : q->nkids ? (q->closed ? "choose it to open its subtree" : "choose it to close its subtree")
				    : "";
	snprintf(a->tipbuf, sizeof a->tipbuf, "%s (%s) line %d%s%s", q->text, graph_kind_name(q->kind),
		 q->sx ? q->sx->line : 0, *what ? ": " : "", what);
	return a->tipbuf;
}

/* the tooltip for the point (X, Y): a tab's, a button's, a radio button's, a part's; NULL where there is none */
static const char *hit_tip(App *a, int x, int y)
{
	if (a->popup)
		return NULL;
	for (int i = 0; i < NTABS; i++)
		if (inside(a->tabs[i], x, y))
			return tab_tip[i];
	Button *bs[12];
	int n = 0;
	bs[n++] = &a->b_quit;
	if (a->tab == TAB_WELCOME)
		bs[n++] = &a->b_rescan;
	if (a->tab == TAB_KITS) {
		for (int i = 0; i < NSUB; i++)
			if (inside(a->subtabs[i], x, y))
				return sub_tip[i];
		bs[n++] = &a->b_console, bs[n++] = &a->b_build, bs[n++] = &a->b_stop, bs[n++] = &a->b_clear;
		if (a->view == SUB_CONF) {
			for (int i = 0; i < 3; i++)
				if (inside(a->radio[i], x, y))
					return mode_tip[i];
			for (int i = 0; i < 2; i++)
				if (inside(a->vkradio[i], x, y))
					return vk_tip[i];
		}
	}
	if (a->tab == TAB_BOARD)
		for (int i = 0; i < a->parts.n && i < 256; i++)
			if (a->hits[i].w && inside(a->hits[i], x, y)) {
				const MachPart *q = &a->parts.v[i];
				snprintf(a->tipbuf, sizeof a->tipbuf, "%s%s: %s%s%s", q->name, q->on ? "" : " (not in this mode)",
					 q->about[0] ? q->about : "", q->about[0] ? " - " : "", q->file[0] ? q->file : "no Lisp file");
				return a->tipbuf;
			}
	if (a->tab == TAB_EXPLORE) {
		bs[n++] = &a->b_translate, bs[n++] = &a->b_refresh;
		if (draw_is_small())
			bs[n++] = &a->b_kit;
	}
	if (a->tab == TAB_ISA) {
		int small = draw_is_small(), graph = small ? a->imode == 1 : a->imode == 0;
		bs[n++] = &a->b_isa, bs[n++] = &a->b_imode;
		if (small)
			bs[n++] = &a->b_entry;
		if (!small || a->imode == 0)
			for (int i = 0; i < a->nfhit; i++)
				if (inside(a->fhit[i], x, y)) {
					const EncPart *p = &a->fpart[i];
					if (p->name[0])
						snprintf(a->tipbuf, sizeof a->tipbuf, "field %s: bits %d..%d (%d bits)", p->name, p->hi, p->lo,
							 p->hi - p->lo + 1);
					else
						snprintf(a->tipbuf, sizeof a->tipbuf, "fixed bits %d..%d: %s ('.' and '-' free)", p->hi, p->lo,
							 p->bits);
					return a->tipbuf;
				}
		if (graph && cur_entry(a) && inside(a->iview, x, y) && !(small && a->imode == 0)) {
			const char *t = node_tip(a, &a->igraph, a->iview, a->ipanx, a->ipany, x, y);
			if (t)
				return t;
		}
		if (!small && inside(inner(&a->toc), x, y)) {
			int row = a->toc.top + (y - inner(&a->toc).y - 2) / line_h(&a->toc);
			if (row >= 0 && row < a->toc.nrows) {
				int e = a->tocmap[a->toc.rows[row].line];
				if (e >= 0 && !a->isa.v[e].enc[0])
					return a->isa.v[e].unread;
				if (e >= 0 && a->isa.v[e].doc[0])
					return a->isa.v[e].doc;
			}
		}
	}
	if (a->tab == TAB_VIEW) {
		bs[n++] = &a->b_file, bs[n++] = &a->b_form, bs[n++] = &a->b_vmode, bs[n++] = &a->b_back;
		if (a->vgraph && a->vform >= 0 && inside(a->gview, x, y)) {
			const char *t = node_tip(a, &a->graph, a->gview, a->panx, a->pany, x, y);
			if (t)
				return t;
		}
	}
	for (int i = 0; i < n; i++)
		if (bs[i]->tip && inside(bs[i]->r, x, y))
			return bs[i]->tip;
	return NULL;
}

/* the tooltip: its words in a box under the pointer, kept on the screen */
static void draw_tip(App *a)
{
	const char *t = hit_tip(a, a->mx, a->my);
	if (!t)
		return;
	Canvas *c = &a->cv;
	int fh = font_h(FONT_R), pad = draw_is_small() ? 2 : 4, w = text_width(t, -1, FONT_R) + 2 * pad;
	int h = fh + 2 * pad, x = a->mx + 8, y = a->my + (draw_is_small() ? 10 : 18);
	if (w > c->w - 2)
		w = c->w - 2;
	if (x + w > c->w - 1)
		x = c->w - 1 - w;
	if (y + h > c->h - 1)
		y = a->my - h - 4;
	cv_fill(c, x, y, w, h, C_FIELD);
	cv_rect(c, (Rect){x, y, w - 1, h - 1}, C_TEXT);
	cv_clip(c, (Rect){x + 1, y + 1, w - 2, h - 2});
	cv_text(c, x + pad, y + pad, t, -1, FONT_R, C_TEXT);
	cv_noclip(c);
}

static void draw(App *a)
{
	Canvas *c = &a->cv;
	cv_noclip(c);
	cv_fill(c, 0, 0, c->w, c->h, C_BG);
	draw_tabs(a);
	if (a->tab == TAB_WELCOME)
		draw_welcome(a);
	else if (a->tab == TAB_KITS)
		draw_kits(a);
	else if (a->tab == TAB_BOARD)
		draw_board(a);
	else if (a->tab == TAB_VIEW)
		draw_view(a);
	else if (a->tab == TAB_ISA)
		draw_isa(a);
	else
		draw_explore(a);
	if (a->popup)
		draw_popup(a);
	a->b_quit.enabled = 1;
	draw_button(c, &a->b_quit, 0);
	int sx = a->page.x + 4;
	cv_clip(c, (Rect){sx, a->b_quit.r.y, a->b_quit.r.x - 16 - sx, a->b_quit.r.h});
	cv_text(c, sx, a->b_quit.r.y + (a->b_quit.r.h - font_h(FONT_R)) / 2, a->status, -1, FONT_R, C_TEXT);
	cv_noclip(c);
	if (a->tipon)
		draw_tip(a);
}

static void viewer_form(App *a, int i);

/* a top-level form's line in the Form list: its line, its head and its name ("120 defa64 add-32") */
static void form_title(const Sx *x, char *out, size_t size)
{
	char h[64] = "", n[96] = "";
	if (x && x->kind == SX_LIST && x->n) {
		if (x->kids[0]->text)
			snprintf(h, sizeof h, "%s", x->kids[0]->text);
		if (x->n > 1) {
			const Sx *y = x->kids[1];
			while (y->kind == SX_PREFIX && y->n)
				y = y->kids[0];
			if (y->text)
				snprintf(n, sizeof n, " %s", y->text);
			else if (y->kind == SX_LIST && y->n && y->kids[0]->text)
				snprintf(n, sizeof n, " (%s", y->kids[0]->text);
		}
	} else if (x && x->text) {
		snprintf(h, sizeof h, "%.60s", x->text);
	}
	for (char *p = h; *p; p++)
		*p = (char)(*p >= 'A' && *p <= 'Z' ? *p + 32 : *p);
	snprintf(out, size, "%d: %s%s", x ? x->line : 0, h, n);
}

/* the Viewer shows REL (a path under src/), highlighted as Lisp; it joins the File list when new */
static void viewer_open(App *a, const char *rel)
{
	if (!rel || !*rel)
		return;
	int at = -1;
	for (int i = 0; i < a->nvpaths; i++)
		if (!strcmp(a->vpaths[i], rel))
			at = i;
	if (at < 0) {
		a->vpaths = xrealloc(a->vpaths, (size_t)(a->nvpaths + 1) * sizeof *a->vpaths);
		snprintf(a->vpaths[a->nvpaths], sizeof *a->vpaths, "%s", rel);
		pane_add(&a->vfiles, rel, C_TEXT, FONT_R);
		at = a->nvpaths++;
	}
	a->vfiles.sel = at;
	char path[PATH_MAX];
	snprintf(path, sizeof path, "%s/src/%s", a->src.buf, rel);
	FILE *f = fopen(path, "r");
	pane_clear(&a->vtext);
	a->vtext.hl = 2;
	if (!f) {
		pane_add(&a->vtext, "; this file cannot be read", 0x8a1a1a, FONT_R);
	} else {
		char line[4096];
		while (fgets(line, sizeof line, f)) {
			size_t l = strlen(line);
			while (l && (line[l - 1] == '\n' || line[l - 1] == '\r'))
				line[--l] = 0;
			for (char *q = line; *q; q++)
				if (*q == '\t')
					*q = ' ';
			pane_add(&a->vtext, line, C_TEXT, FONT_R);
		}
		fclose(f);
	}
	a->vtext.top = 0, a->vtext.follow = 0;
	pane_clamp(&a->vtext);
	snprintf(a->file_label, sizeof a->file_label, "%s", rel);
	a->tab = TAB_VIEW;
	/* its forms, read; the first definition chosen */
	snprintf(a->vrel, sizeof a->vrel, "%s", rel);
	sx_free(a->vsx);
	a->vsx = sx_read_file(path);
	pane_clear(&a->vforms);
	a->vform = -1;
	int first = -1;
	for (int i = 0; i < sx_count(a->vsx); i++) {
		char l[160];
		form_title(sx_form(a->vsx, i), l, sizeof l);
		pane_add(&a->vforms, l, C_TEXT, FONT_R);
		char h[64];
		if (first < 0 && sx_head(sx_form(a->vsx, i), h, sizeof h) && !strncmp(h, "def", 3) &&
		    strcmp(h, "defpackage"))
			first = i;
	}
	viewer_form(a, first >= 0 ? first : sx_count(a->vsx) ? 0 : -1);
}

/* the pan kept inside the graph's picture */
static void pan_clamp(const Graph *g, Rect view, int *panx, int *pany)
{
	int m = draw_is_small() ? 6 : 16;
	int mx = g->w + m - view.w, my = g->h + m - view.h;
	if (*panx > mx)
		*panx = mx;
	if (*pany > my)
		*pany = my;
	if (*panx < 0)
		*panx = 0;
	if (*pany < 0)
		*pany = 0;
}

/* a graph of FORM for VIEW: subtrees closed past twice the rows it shows, the root in sight */
static void graph_for(Graph *g, const Sx *form, Rect view, int *panx, int *pany)
{
	int rows = view.h / (font_h(FONT_R) + (draw_is_small() ? 6 : 13));
	graph_build(g, form, rows * 2 > 12 ? rows * 2 : 12);
	*panx = 0;
	*pany = g->n ? g->v[0].y - view.h / 3 : 0;
	pan_clamp(g, view, panx, pany);
}

/* the Viewer's form I: marked in the text, scrolled to, its graph made */
static void viewer_form(App *a, int i)
{
	const Sx *x = sx_form(a->vsx, i);
	a->vform = x ? i : -1;
	a->vforms.sel = a->vform;
	a->vtext.nmark = 0;
	if (!x) {
		snprintf(a->form_label, sizeof a->form_label, "(no forms)");
		a->vgraph = 0;
		return;
	}
	form_title(x, a->form_label, sizeof a->form_label);
	int lines = 1;
	const char *t = sx_text(a->vsx);
	for (int k = x->off; k < x->end; k++)
		lines += t[k] == '\n';
	a->vtext.mark0 = x->line - 1, a->vtext.nmark = lines;
	int r = 0;
	while (r < a->vtext.nrows && a->vtext.rows[r].line < x->line - 1)
		r++;
	a->vtext.top = r > 2 ? r - 2 : 0;
	a->vtext.follow = 0;
	pane_clamp(&a->vtext);
	graph_for(&a->graph, x, a->gview, &a->panx, &a->pany);
}

/* the definition of the symbol NAME in the tree (sexp.h's index): its file in the Viewer, its form chosen */
static void viewer_jump(App *a, const char *sym)
{
	char file[256], name[128];
	snprintf(name, sizeof name, "%s", sym); /* SYM is in the file's forms, which a new file frees */
	int line;
	if (!sx_find_def(a->src.buf, name, a->vrel, file, sizeof file, &line)) {
		snprintf(a->status, sizeof a->status, "%s: no (def... %s) in the tree's Lisp", name, name);
		return;
	}
	if (a->nhist == (int)(sizeof a->hist / sizeof *a->hist)) {
		memmove(a->hist, a->hist + 1, sizeof a->hist - sizeof *a->hist);
		a->nhist--;
	}
	snprintf(a->hist[a->nhist].rel, sizeof a->hist[a->nhist].rel, "%s", a->vrel);
	a->hist[a->nhist].form = a->vform;
	a->hist[a->nhist].graph = a->vgraph;
	a->nhist++;
	int g = a->vgraph;
	if (strcmp(file, a->vrel))
		viewer_open(a, file);
	int f = sx_form_at_line(a->vsx, line);
	if (f >= 0)
		viewer_form(a, f);
	a->vgraph = g && a->vform >= 0;
	snprintf(a->status, sizeof a->status, "%s: src/%s:%d (Back returns)", name, file, line);
}

static void viewer_back(App *a)
{
	if (!a->nhist)
		return;
	a->nhist--;
	if (strcmp(a->hist[a->nhist].rel, a->vrel))
		viewer_open(a, a->hist[a->nhist].rel);
	viewer_form(a, a->hist[a->nhist].form);
	a->vgraph = a->hist[a->nhist].graph && a->vform >= 0;
}

/* the File list: the parts' Lisp files of the chosen console */
static void viewer_files(App *a)
{
	pane_clear(&a->vfiles);
	a->nvpaths = 0;
	a->vfiles.sel = -1;
	for (int i = 0; i < a->parts.n; i++) {
		const char *f = a->parts.v[i].file;
		int dup = !*f;
		for (int k = 0; k < a->nvpaths && !dup; k++)
			dup = !strcmp(a->vpaths[k], f);
		if (dup)
			continue;
		a->vpaths = xrealloc(a->vpaths, (size_t)(a->nvpaths + 1) * sizeof *a->vpaths);
		snprintf(a->vpaths[a->nvpaths++], sizeof *a->vpaths, "%s", f);
		pane_add(&a->vfiles, f, C_TEXT, FONT_R);
	}
	pane_clear(&a->vtext);
	pane_add(&a->vtext, "; choose a file above, or a part on the Board", 0x5a7a5a, FONT_R);
	sx_free(a->vsx);
	a->vsx = NULL;
	a->vrel[0] = 0;
	pane_clear(&a->vforms);
	viewer_form(a, -1);
	snprintf(a->file_label, sizeof a->file_label, "(%d files)", a->nvpaths);
}

static void describe(App *a)
{
	if (a->cur < 0) {
		pane_text(&a->comp, "No console chosen.");
		a->kit[0] = 0;
		return;
	}
	MachInfo *mi = &a->machs[a->cur];
	for (int i = 0; i < 3; i++) {
		a->modes_ok[i] = 0;
		for (int k = 0; k < mi->nmodes; k++)
			a->modes_ok[i] |= !strcmp(mi->modes[k], mode_name[i]);
	}
	if (!a->modes_ok[a->mode])
		for (int i = 0; i < 3; i++)
			if (!strcmp(mi->modes[0], mode_name[i]))
				a->mode = i;
	mach_parts_free(&a->parts);
	char *t = mach_describe(a->src.buf, mi->name, mode_name[a->mode], a->kit, sizeof a->kit, &a->parts);
	pane_text(&a->comp, t);
	free(t);
	viewer_files(a);
	if (!a->out_edited) {
		char o[PATH_MAX];
		default_out(a->src.buf, mi->name, mode_name[a->mode], o, sizeof o);
		field_set(&a->out, o);
	}
	if (mi->refused[0])
		snprintf(a->status, sizeof a->status, "%s is a skeleton: it has no kit yet", mi->name);
	else
		snprintf(a->status, sizeof a->status, "Ready to build %s", a->kit);
}

/* ---- the ISA tab: src/isa/<isa> as isa.c reads it ---- */

static const uint32_t field_col[6] = {0xccccff, 0xccffcc, 0xffcc99, 0xffccff, 0x99ffff, 0xffff99};

/* an encoding's rows: 32 bits a row (one row for a narrower ISA), each this high */
static int enc_rows(int w) { return w <= 0 ? 1 : (w + 31) / 32; }
static int enc_row_h(void) { return draw_is_small() ? font_h(FONT_R) + 5 : 2 * font_h(FONT_R) + 12; }

static const IsaEntry *cur_entry(const App *a)
{
	return a->ientry >= 0 && a->ientry < a->isa.n ? &a->isa.v[a->ientry] : NULL;
}

/* the bit diagram of ENC in R, MSB first: a fixed bit by its value, a free one blank, a field one box with its
   name; on the large screen each part's bit numbers over it. The boxes into fhit for the tooltips */
static void enc_draw(App *a, Canvas *c, Rect r, const char *enc)
{
	EncPart parts[160];
	int np, w = enc_parse(enc, parts, 160, &np);
	a->nfhit = 0;
	if (w <= 0)
		return;
	int per = w < 32 ? w : 32, small = draw_is_small(), fh = font_h(FONT_R);
	int cw = (r.w - 2) / per;
	if (cw > (small ? 12 : 32))
		cw = small ? 12 : 32;
	int x0 = r.x + (r.w - cw * per) / 2, rh = enc_row_h();
	for (int row = 0; row < enc_rows(w); row++) {
		int top = w - 1 - row * 32, bot = top - per + 1 < 0 ? 0 : top - per + 1;
		int y = r.y + row * rh, by = y + (small ? 1 : fh + 3), bh = small ? fh + 3 : fh + 8;
		for (int i = 0; i < np; i++) {
			const EncPart *p = &parts[i];
			int hi = p->hi < top ? p->hi : top, lo = p->lo > bot ? p->lo : bot;
			if (hi < lo)
				continue;
			int px = x0 + (top - hi) * cw, pw = (hi - lo + 1) * cw;
			if (p->name[0]) {
				cv_fill(c, px, by, pw, bh, field_col[i % 6]);
				cv_rect(c, (Rect){px, by, pw - 1, bh - 1}, C_TEXT);
				int n = (int)strlen(p->name), room = (pw - 2) / font_w(FONT_R);
				if (n > room)
					n = room;
				cv_text(c, px + (pw - text_width(p->name, n, FONT_R)) / 2, by + (bh - fh) / 2, p->name, n, FONT_R,
					C_TEXT);
			} else {
				for (int b = hi; b >= lo; b--) {
					char ch = p->bits[p->hi - b];
					int bx = x0 + (top - b) * cw, fixed = ch == '0' || ch == '1';
					cv_fill(c, bx, by, cw, bh, fixed ? 0xe6e6e6 : 0xffffff);
					cv_rect(c, (Rect){bx, by, cw - 1, bh - 1}, 0x7c7c7c);
					if (fixed)
						cv_text(c, bx + (cw - font_w(FONT_B)) / 2, by + (bh - font_h(FONT_B)) / 2, &ch, 1, FONT_B,
							C_TEXT);
				}
			}
			if (!small) {
				char t[8];
				snprintf(t, sizeof t, "%d", hi);
				cv_text(c, px + 1, y, t, -1, FONT_R, C_GREY);
				if (lo == bot && bot == 0) { /* the lowest bit's number at the right end */
					snprintf(t, sizeof t, "%d", lo);
					cv_text(c, px + pw - text_width(t, -1, FONT_R) - 1, y, t, -1, FONT_R, C_GREY);
				}
			}
			if (a->nfhit < 160) {
				a->fhit[a->nfhit] = (Rect){px, by, pw, bh};
				a->fpart[a->nfhit] = *p;
				a->fpart[a->nfhit].hi = hi, a->fpart[a->nfhit].lo = lo;
				a->nfhit++;
			}
		}
	}
}

/* the ISA tab's places, after its entry changed (an encoding's rows) or the window's size */
static void isa_geometry(App *a, Rect P, int bh, int g)
{
	int small = draw_is_small(), fb = font_h(FONT_B), fh = font_h(FONT_R);
	int lw = text_width("ISA:", -1, FONT_B) + 6;
	const IsaEntry *e = cur_entry(a);
	EncPart tmp[1];
	int np, w = e && e->enc[0] ? enc_parse(e->enc, tmp, 0, &np) : 32;
	int ench = enc_rows(w) * enc_row_h() + 2;
	int mw = text_width("Encoding", -1, FONT_B) + 8 + (small ? 0 : 16);
	if (small) {
		int ew = text_width("Ins:", -1, FONT_B) + 6;
		a->b_isa.r = (Rect){P.x + ew, P.y, P.w - ew, bh};
		a->isalist.r = (Rect){P.x + ew + BV, P.y + bh, P.w - ew - 2 * BV, P.h - bh - BV};
		int y2 = P.y + bh + 2;
		a->b_imode.r = (Rect){P.x + P.w - mw, y2, mw, bh};
		a->b_entry.r = (Rect){P.x + ew, y2, a->b_imode.r.x - 2 - P.x - ew, bh};
		a->toc.r = (Rect){P.x + ew + BV, y2 + bh, P.w - ew - 2 * BV, P.y + P.h - y2 - bh - BV};
		int y3 = y2 + bh + g;
		a->f_enc = (Rect){P.x, y3, P.w, ench};
		a->encr = a->f_enc;
		a->infor = (Rect){P.x, y3 + ench + 2, P.w, P.y + P.h - y3 - ench - 2};
		a->ibox = (Rect){P.x, y3, P.w, P.y + P.h - y3};
	} else {
		a->b_isa.r = (Rect){P.x + lw, P.y, P.w / 2 - lw, bh};
		a->isalist.r = (Rect){P.x + lw + BV, P.y + bh, P.w / 2 - lw - 2 * BV, P.h - bh - BV};
		a->b_imode.r = (Rect){P.x + P.w - mw, P.y, mw, bh};
		int y1 = P.y + bh + g, tw = P.w * 2 / 7 < 330 ? P.w * 2 / 7 : 330;
		a->f_toc = (Rect){P.x, y1, tw, P.y + P.h - y1};
		a->toc.r = frame_inside(a->f_toc);
		int rx = P.x + tw + g, rw = P.x + P.w - rx;
		a->f_enc = (Rect){rx, y1, rw, fb + ench + 16};
		a->encr = frame_inside(a->f_enc);
		a->encr.y += 2;
		a->infor = (Rect){rx, a->f_enc.y + a->f_enc.h + 4, rw, 3 * (fh + 2)};
		int by = a->infor.y + a->infor.h + g;
		a->ibox = (Rect){rx, by, rw, P.y + P.h - by};
	}
	a->itext.r = a->ibox;
	int lh = graph_legend_height(a->ibox.w - 2 * BV - 8);
	a->iview = (Rect){a->ibox.x + BV, a->ibox.y + BV, a->ibox.w - 2 * BV, a->ibox.h - 2 * BV - lh - (small ? 3 : 8)};
	a->ilegend = (Rect){a->ibox.x + BV + 4, a->iview.y + a->iview.h + (small ? 2 : 4), a->ibox.w - 2 * BV - 8, lh};
	pane_rewrap(&a->toc);
	pane_clamp(&a->toc);
	pane_rewrap(&a->itext);
	pane_clamp(&a->itext);
}

static void isa_relayout(App *a)
{
	int small = draw_is_small(), bh = small ? 12 : font_h(FONT_R) + 12, g = small ? 3 : 8;
	Rect P = small ? (Rect){a->page.x + 3, a->page.y + 3, a->page.w - 6, a->page.h - 6}
		       : (Rect){a->page.x + 10, a->page.y + 10, a->page.w - 20, a->page.h - 20};
	isa_geometry(a, P, bh, g);
}

/* entry I of the ISA chosen: its encoding, its behaviour's graph (the definition, its options closed) and text */
static void isa_entry(App *a, int i)
{
	if (i < 0 || i >= a->isa.n)
		i = -1;
	a->ientry = i;
	a->toc.sel = -1;
	for (int k = 0; k < a->toc.n; k++)
		if (a->tocmap[k] == i && i >= 0)
			a->toc.sel = k;
	pane_clear(&a->itext);
	a->itext.hl = 2;
	const IsaEntry *e = cur_entry(a);
	if (!e) {
		snprintf(a->entry_label, sizeof a->entry_label, "(none)");
		a->igraph.n = 0;
		isa_relayout(a);
		return;
	}
	snprintf(a->entry_label, sizeof a->entry_label, "%s%s", e->name, e->enc[0] ? "" : " (unread)");
	const char *t = sx_text(a->isa.sx[e->file]);
	int b = e->form->off;
	while (b > 0 && t[b - 1] != '\n')
		b--;
	char line[4096];
	int k = 0;
	for (int p = b; p <= e->form->end; p++) {
		if (p == e->form->end || t[p] == '\n' || k == (int)sizeof line - 1) {
			line[k] = 0;
			pane_add(&a->itext, line, C_TEXT, FONT_R);
			k = 0;
			if (p == e->form->end)
				break;
			continue;
		}
		line[k++] = t[p] == '\t' ? ' ' : t[p];
	}
	a->itext.top = 0;
	isa_relayout(a);
	graph_for(&a->igraph, e->form, a->iview, &a->ipanx, &a->ipany);
	/* the options and the arguments before the behaviour closed: the body is what it does */
	if (a->igraph.n) {
		const GNode *r = &a->igraph.v[0];
		for (int c = 0; c < r->nkids && c + 1 < e->body; c++) {
			GNode *q = &a->igraph.v[r->kid0 + c];
			if (q->nkids)
				q->closed = 1;
			if (q->kind == G_CALL && c > 0) /* (w) of (defa64w base (w) ...): the definer's argument, data */
				q->kind = G_LIST;
		}
		graph_layout(&a->igraph);
		a->ipany = a->igraph.v[0].y - a->iview.h / 3;
		pan_clamp(&a->igraph, a->iview, &a->ipanx, &a->ipany);
	}
}

/* ISA I of src/isa read, its contents listed */
static void isa_choose(App *a, int i)
{
	if (i < 0 || i >= a->nisas)
		return;
	isa_free(&a->isa);
	a->isacur = a->isalist.sel = i;
	isa_load(a->src.buf, a->isanames[i], &a->isa);
	Isa *s = &a->isa;
	snprintf(a->isa_label, sizeof a->isa_label, "%s - %s", s->name, s->title);
	snprintf(a->isatip, sizeof a->isatip, "%s: %d entries, %d encodings read%s%s. %s", s->title, s->n, s->nread,
		 s->unread[0] ? "; unread: " : "", s->unread, s->notes);
	pane_clear(&a->toc);
	free(a->tocmap);
	a->tocmap = xmalloc((size_t)(3 * s->n + 4) * sizeof *a->tocmap);
	int lastf = -1;
	char lasts[96] = "";
	if (!s->n) {
		a->tocmap[a->toc.n] = -1;
		pane_add(&a->toc, "(unread)", C_ERROR, FONT_B);
		a->tocmap[a->toc.n] = -1;
		pane_add(&a->toc, s->unread, C_GREY, FONT_R);
	}
	int first = -1;
	for (int k = 0; k < s->n; k++) {
		const IsaEntry *e = &s->v[k];
		if (e->file != lastf) {
			a->tocmap[a->toc.n] = -1;
			pane_add(&a->toc, s->files[e->file] + 4, C_TEXT, FONT_B); /* the path under isa/ */
			lastf = e->file;
			lasts[0] = 0;
		}
		if (e->section[0] && strcmp(e->section, lasts)) {
			char l[128];
			snprintf(l, sizeof l, " %s", e->section);
			a->tocmap[a->toc.n] = -1;
			pane_add(&a->toc, l, C_STATUS, FONT_R);
			snprintf(lasts, sizeof lasts, "%s", e->section);
		}
		char l[128];
		snprintf(l, sizeof l, "   %s%s", e->name, e->enc[0] ? "" : "  (unread)");
		a->tocmap[a->toc.n] = k;
		pane_add(&a->toc, l, e->enc[0] ? C_TEXT : C_GREY, FONT_R);
		if (first < 0 && e->enc[0])
			first = k;
	}
	a->toc.top = 0;
	isa_entry(a, first >= 0 ? first : s->n ? 0 : -1);
}

static char macro_src[PATH_MAX];
static int tree_macro(const char *name) { return sx_is_macro(macro_src, name); }

static void isa_init(App *a)
{
	snprintf(macro_src, sizeof macro_src, "%s", a->src.buf);
	graph_macro_test(tree_macro);
	free(a->isanames);
	a->nisas = isa_names(a->src.buf, &a->isanames);
	pane_clear(&a->isalist);
	for (int i = 0; i < a->nisas; i++)
		pane_add(&a->isalist, a->isanames[i], C_TEXT, FONT_R);
	a->isacur = -1;
	snprintf(a->isa_label, sizeof a->isa_label, "(no ISAs)");
}

/* the ISA's entry for NAME, or the first; the ISA NAME read when it is not */
static void isa_show(App *a, const char *isa, const char *insn)
{
	for (int i = 0; isa && i < a->nisas; i++)
		if (!strcmp(a->isanames[i], isa))
			isa_choose(a, i);
	if (a->isacur < 0 && a->nisas)
		isa_choose(a, 0);
	for (int k = 0; insn && k < a->isa.n; k++)
		if (!strcasecmp(a->isa.v[k].name, insn)) {
			isa_entry(a, k);
			int r = 0;
			while (r < a->toc.nrows && a->toc.rows[r].line < a->toc.sel)
				r++;
			a->toc.top = r - visible(&a->toc) / 3;
			pane_clamp(&a->toc);
			break;
		}
}

static void draw_isa(App *a)
{
	Canvas *c = &a->cv;
	int small = draw_is_small(), fh = font_h(FONT_R);
	if (a->isacur < 0 && a->nisas)
		isa_choose(a, 0);
	a->b_isa.enabled = a->nisas > 0;
	draw_label(c, a->b_isa.r, small ? "Ins:" : "ISA:");
	if (small)
		cv_text(c, a->b_isa.r.x - text_width("Ins:", -1, FONT_B) - 4, a->b_isa.r.y + 2, "ISA:", -1, FONT_B, C_TEXT);
	draw_option(c, &a->b_isa);
	const IsaEntry *e = cur_entry(a);
	a->b_imode.enabled = e != NULL;
	a->b_imode.label = small ? (a->imode == 0 ? "Graph" : a->imode == 1 ? "Text" : "Bits")
				 : (a->imode == 0 ? "Text" : "Graph");
	draw_button(c, &a->b_imode, 0);
	if (!small) {
		char n[160];
		snprintf(n, sizeof n, "%d entries, %d read", a->isa.n, a->isa.nread);
		int x = a->b_isa.r.x + a->b_isa.r.w + 12;
		cv_clip(c, (Rect){x, a->b_isa.r.y, a->b_imode.r.x - 8 - x, a->b_isa.r.h});
		cv_text(c, x, a->b_isa.r.y + (a->b_isa.r.h - fh) / 2, n, -1, FONT_R, a->isa.nread ? C_TEXT : C_ERROR);
		cv_noclip(c);
		cv_frame(c, a->f_toc, "Contents");
		draw_pane(c, &a->toc, 1);
		cv_frame(c, a->f_enc, "Encoding");
	} else {
		a->b_entry.enabled = a->isa.n > 0;
		cv_text(c, a->b_isa.r.x - text_width("Ins:", -1, FONT_B) - 4, a->b_entry.r.y + 2, "Ins:", -1, FONT_B, C_TEXT);
		draw_option(c, &a->b_entry);
	}
	int show_enc = !small || a->imode == 0;
	if (show_enc) {
		if (e && e->enc[0])
			enc_draw(a, c, a->encr, e->enc);
		else {
			a->nfhit = 0;
			const char *why = e ? e->unread : a->isa.unread;
			cv_clip(c, a->encr);
			cv_text(c, a->encr.x + 4, a->encr.y + 2, "unread:", -1, FONT_B, C_ERROR);
			cv_text(c, a->encr.x + 4 + text_width("unread: ", -1, FONT_B), a->encr.y + 2, why, -1, FONT_R, C_ERROR);
			cv_noclip(c);
		}
		/* what it is: its definer and its place, its doc, its models or why it is unread */
		Rect r = a->infor;
		cv_clip(c, r);
		if (e) {
			char l1[512], l2[512];
			snprintf(l1, sizeof l1, "%s (%s) src/%s:%d", e->name, e->definer, a->isa.files[e->file], e->line);
			snprintf(l2, sizeof l2, "%s%s%s", e->doc, e->doc[0] && e->models[0] ? "  " : "", e->models[0] ? e->models : "");
			int y = r.y;
			cv_text(c, r.x, y, l1, -1, FONT_B, C_TEXT);
			y += fh + 2;
			if (l2[0])
				cv_text(c, r.x, y, l2, -1, FONT_R, C_TEXT), y += fh + 2;
			if (e->nenc > 1) {
				char l3[96];
				snprintf(l3, sizeof l3, "the table has %d encodings of this name (by model): the last one shown",
					 e->nenc);
				cv_text(c, r.x, y, l3, -1, FONT_R, C_GREY);
			} else if (!e->enc[0]) {
				cv_text(c, r.x, y, e->unread, -1, FONT_R, C_ERROR);
			}
		} else {
			cv_text(c, r.x, r.y, a->isa.notes, -1, FONT_R, C_TEXT);
		}
		cv_noclip(c);
	}
	if (!e)
		return;
	int graph = small ? a->imode == 1 : a->imode == 0;
	if (small && a->imode == 0)
		return;
	if (graph)
		draw_graph_box(c, a->ibox, a->iview, a->ilegend, &a->igraph, a->ipanx, a->ipany);
	else
		draw_pane(c, &a->itext, 1);
}

/* ---- the kits already built: kit.* in SRC/build-kit/<console>.<mode>, kit and kit.* in CMake's SRC/build* ---- */

static int is_kit(const char *dir, const char *name, char *path, size_t size)
{
	if (strcmp(name, "kit") && strncmp(name, "kit.", 4))
		return 0;
	size_t n = strlen(name);
	if (n > 2 && name[n - 2] == '.' && (name[n - 1] == 'c' || name[n - 1] == 'h'))
		return 0;
	snprintf(path, size, "%s/%s", dir, name);
	struct stat st;
	return !stat(path, &st) && S_ISREG(st.st_mode) && (st.st_mode & 0111);
}

static void kits_in(App *a, const char *dir)
{
	DIR *d = opendir(dir);
	struct dirent *e;
	while (d && (e = readdir(d)) != NULL) {
		char p[PATH_MAX];
		if (!is_kit(dir, e->d_name, p, sizeof p))
			continue;
		a->kitpaths = xrealloc(a->kitpaths, (size_t)(a->nkits + 1) * sizeof *a->kitpaths);
		a->kitpaths[a->nkits++] = xstrdup(p);
		(void)dir;
	}
	if (d)
		closedir(d);
}

/* "machine mode" of a kit: from kit.<console>.<model>.<mode>, else from the XSPE_MACHINE and XSPE_MODE of the
   CMakeCache.txt beside it (a CMake build's kit is named kit) */
static void kit_machine(const char *path, char *out, size_t size)
{
	const char *b = strrchr(path, '/');
	b = b ? b + 1 : path;
	char m[32] = "", md[8] = "";
	if (sscanf(b, "kit.%31[^.].%*[^.].%7s", m, md) == 2) {
		snprintf(out, size, "%s %s", m, md);
		return;
	}
	char cache[PATH_MAX];
	snprintf(cache, sizeof cache, "%.*s/CMakeCache.txt", (int)(b - path - 1 > 0 ? b - path - 1 : 0), path);
	FILE *f = fopen(cache, "r");
	char line[1024];
	while (f && fgets(line, sizeof line, f)) {
		if (!strncmp(line, "XSPE_MACHINE:", 13))
			sscanf(strchr(line, '=') + 1, "%31s", m);
		else if (!strncmp(line, "XSPE_MODE:", 10))
			sscanf(strchr(line, '=') + 1, "%7s", md);
	}
	if (f)
		fclose(f);
	snprintf(out, size, "%s %s", m[0] ? m : "?", md[0] ? md : "hle");
}

static int cmp_str(const void *x, const void *y) { return strcmp(*(char *const *)x, *(char *const *)y); }

static void find_kits(App *a)
{
	char want[PATH_MAX] = "";
	if (a->kitsel >= 0 && a->kitsel < a->nkits)
		snprintf(want, sizeof want, "%s", a->kitpaths[a->kitsel]);
	for (int i = 0; i < a->nkits; i++)
		free(a->kitpaths[i]);
	a->nkits = 0;
	DIR *d = opendir(a->src.buf);
	struct dirent *e;
	while (d && (e = readdir(d)) != NULL) {
		if (strncmp(e->d_name, "build", 5))
			continue;
		char p[PATH_MAX];
		snprintf(p, sizeof p, "%s/%s", a->src.buf, e->d_name);
		kits_in(a, p);
		if (!strcmp(e->d_name, "build-kit")) {
			DIR *k = opendir(p);
			struct dirent *f;
			while (k && (f = readdir(k)) != NULL) {
				if (f->d_name[0] == '.')
					continue;
				char q[PATH_MAX + 256];
				snprintf(q, sizeof q, "%s/%s", p, f->d_name);
				kits_in(a, q);
			}
			if (k)
				closedir(k);
		}
	}
	if (d)
		closedir(d);
	if (a->nkits > 1)
		qsort(a->kitpaths, (size_t)a->nkits, sizeof *a->kitpaths, cmp_str);
	a->kitmach = xrealloc(a->kitmach, (size_t)(a->nkits + 1) * sizeof *a->kitmach);
	for (int i = 0; i < a->nkits; i++)
		kit_machine(a->kitpaths[i], a->kitmach[i], sizeof a->kitmach[i]);
	pane_clear(&a->kits);
	a->kitsel = -1;
	size_t sl = strlen(a->src.buf);
	for (int i = 0; i < a->nkits; i++) {
		const char *p = a->kitpaths[i];
		const char *rel = !strncmp(p, a->src.buf, sl) && p[sl] == '/' ? p + sl + 1 : p;
		const char *base = strrchr(p, '/');
		if (base && !strncmp(base + 1, "kit.", 4))
			rel = base + 1; /* its name says all; a CMake build's kit keeps its folder */
		char l[PATH_MAX + 80];
		snprintf(l, sizeof l, "%-10s %s", a->kitmach[i], rel);
		pane_add(&a->kits, l, C_TEXT, FONT_R);
		if (!strcmp(p, want))
			a->kitsel = i;
	}
	if (a->kitsel < 0 && a->nkits)
		a->kitsel = 0;
	a->kits.sel = a->kitsel;
}

/* a first program for the main CPU of MACHINE ("machine mode"), in its usual syntax */
static const char *sample_for(const char *machine)
{
	char m[32] = "";
	sscanf(machine, "%31s", m);
	static const char *const ppc[] = {"ps3", "gc", "wii", "wiiu", "x360", NULL};
	static const char *const a64[] = {"nx", "ounce", "android", "s20p", NULL};
	static const char *const mips[] = {"ps1", "ps2", "n64", "psp", NULL};
	static const char *const x86[] = {"ps4", "ps5", "xbox", "xone", "xsx", "q35", "towns", NULL};
	for (int i = 0; ppc[i]; i++)
		if (!strcmp(m, ppc[i]))
			return "# PowerPC: the sum of r4 words from r3 into r6\n"
			       "        li      r6, 0\n"
			       "loop:   lwz     r5, 0(r3)\n"
			       "        add     r6, r6, r5\n"
			       "        addi    r3, r3, 4\n"
			       "        addic.  r4, r4, -1\n"
			       "        bne     loop\n"
			       "        blr\n";
	for (int i = 0; a64[i]; i++)
		if (!strcmp(m, a64[i]))
			return "// A64: the sum of x1 words from x0 into x2\n"
			       "        mov     x2, #0\n"
			       "loop:   ldr     w3, [x0], #4\n"
			       "        add     x2, x2, x3\n"
			       "        subs    x1, x1, #1\n"
			       "        b.ne    loop\n"
			       "        ret\n";
	for (int i = 0; mips[i]; i++)
		if (!strcmp(m, mips[i]))
			return "# MIPS: the sum of a1 words from a0 into v0\n"
			       "        move    $v0, $zero\n"
			       "loop:   lw      $t0, 0($a0)\n"
			       "        addiu   $a1, $a1, -1\n"
			       "        addu    $v0, $v0, $t0\n"
			       "        bnez    $a1, loop\n"
			       "        addiu   $a0, $a0, 4\n"
			       "        jr      $ra\n"
			       "        nop\n";
	for (int i = 0; x86[i]; i++)
		if (!strcmp(m, x86[i]))
			return "; x86-64: the sum of rsi dwords from rdi into rax\n"
			       "        xor     eax, eax\n"
			       "loop:   mov     edx, [rdi]\n"
			       "        add     rax, rdx\n"
			       "        add     rdi, 4\n"
			       "        dec     rsi\n"
			       "        jnz     loop\n"
			       "        ret\n";
	return "; the guest's assembly, in its own syntax\n";
}

static void scan(App *a, const char *want)
{
	free(a->machs);
	a->nmach = mach_list(a->src.buf, &a->machs);
	pane_clear(&a->list);
	a->cur = -1;
	int built = 0, skel = 0;
	for (int i = 0; i < a->nmach; i++) {
		char l[160];
		snprintf(l, sizeof l, "%-9s %s", a->machs[i].name, a->machs[i].title);
		pane_add(&a->list, l, a->machs[i].refused[0] ? C_GREY : C_TEXT, FONT_R);
		if (want && !strcmp(want, a->machs[i].name))
			a->cur = i;
		a->machs[i].refused[0] ? skel++ : built++;
	}
	if (a->cur < 0)
		for (int i = 0; i < a->nmach && a->cur < 0; i++)
			if (!a->machs[i].refused[0])
				a->cur = i;
	a->list.sel = a->cur;
	describe(a);
	find_kits(a);
	char w[2048];
	snprintf(w, sizeof w,
		 "xspe's kit builder\n"
		 "xspe describes consoles in Lisp: their processors, their hardware, their system software. A kit is "
		 "one console's emulator, kit.<console>.<model>.<mode>, made from that description with this "
		 "computer's C compiler. This program makes kits without CMake.\n"
		 "\n"
		 "The tree below has %d consoles: %d that build and %d skeletons (their parts are described, not yet "
		 "joined), and %d kits are built already.\n"
		 "\n"
		 "Kit manager: choose a console and a mode, read what it is made of, press Build. The log shows each "
		 "command and its output.\n"
		 "Compiler Explorer: choose a kit you built, write the guest's assembly, and read the host code the "
		 "kit's recompiler makes of it.\n",
		 a->nmach, built, skel, a->nkits);
	pane_text(&a->wel, w);
	if (!a->nmach) {
		snprintf(a->status, sizeof a->status, "No src/sys/*/machine.cmake under %s", a->src.buf);
		pane_text(&a->comp, "This is not an xspe source tree: give the folder that has CMakeLists.txt and src/sys "
				    "in Source tree (the Welcome tab), then Rescan.");
	}
}

static uint32_t line_colour(const char *s, int *font)
{
	*font = FONT_R;
	if (!strncmp(s, "$ ", 2))
		return C_CMD;
	if (!strncmp(s, "== ", 3)) {
		*font = FONT_B;
		return strstr(s, "failed") || strstr(s, "stopped") ? C_ERROR : C_STATUS;
	}
	if (s[0] == '[') {
		*font = FONT_B;
		return C_TEXT;
	}
	if (!strncmp(s, "-- ", 3))
		return C_STATUS;
	if (strstr(s, "error") || strstr(s, "Error") || strstr(s, "FAILED"))
		return C_ERROR;
	if (strstr(s, "warning"))
		return C_WARN;
	return C_TEXT;
}

static void log_line(App *a, const char *s)
{
	int font;
	uint32_t col = line_colour(s, &font);
	pane_add(&a->log, s, col, font);
	if (a->logf) {
		fputs(s, a->logf);
		fputc('\n', a->logf);
	}
}

static void log_bytes(App *a, const char *b, size_t n)
{
	for (size_t i = 0; i < n; i++) {
		if (b[i] == '\n' || a->npart == (int)sizeof a->part - 1) {
			a->part[a->npart] = 0;
			log_line(a, a->part);
			a->npart = 0;
			if (b[i] == '\n')
				continue;
		}
		if (b[i] != '\r')
			a->part[a->npart++] = b[i];
	}
}

/* a child in its own process group, its stdout and stderr into the pipe it returns (-1: none started) */
#ifdef __DJGPP__
/* DOS: the child's status, as spawn_piped ran it to its end (spawn.h) */
static int dos_status;
#endif

/* the status of the child PID that spawn_piped started, once its output has ended */
static void child_wait(pid_t pid, int *st)
{
#ifdef __DJGPP__
	(void)pid;
	*st = dos_status;
#else
	waitpid(pid, st, 0);
#endif
}

/* the child's process group ended (Stop, Quit) */
static void child_kill(pid_t pid)
{
#ifdef __DJGPP__
	(void)pid; /* nothing runs beside the GUI on DOS */
#else
	kill(-pid, SIGTERM);
#endif
}

static int spawn_piped(char *const argv[], pid_t *pidp, char *err, size_t errsize)
{
#ifdef __DJGPP__
	/* DOS: no fork(): the command runs to its end now, its output into a file the caller reads as a pipe */
	char path[PATH_MAX];
	snprintf(path, sizeof path, "%s/gui-run.txt", getenv("TMPDIR") ? getenv("TMPDIR") : ".");
	dos_status = dos_run(argv, NULL, path);
	int fd = open(path, O_RDONLY);
	if (fd < 0) {
		snprintf(err, errsize, "%s: %s", path, strerror(errno));
		return -1;
	}
	*pidp = 1;
	return fd;
#endif
	int p[2];
	if (pipe(p)) {
		snprintf(err, errsize, "pipe: %s", strerror(errno));
		return -1;
	}
	pid_t pid = fork();
	if (pid < 0) {
		snprintf(err, errsize, "fork: %s", strerror(errno));
		close(p[0]), close(p[1]);
		return -1;
	}
	if (pid == 0) {
		setpgid(0, 0);
		close(p[0]);
		dup2(p[1], 1);
		dup2(p[1], 2);
		if (p[1] > 2)
			close(p[1]);
		int nul = open("/dev/null", O_RDONLY);
		if (nul >= 0)
			dup2(nul, 0);
		execv(argv[0], argv);
		fprintf(stderr, "%s: %s\n", argv[0], strerror(errno));
		_exit(127);
	}
	setpgid(pid, pid);
	close(p[1]);
	*pidp = pid;
	return p[0];
}

static void build_start(App *a)
{
	if (a->pid || a->cur < 0)
		return;
	a->view = SUB_LOG; /* the log shows while it builds */
	MachInfo *mi = &a->machs[a->cur];
	char jobs[16], logp[PATH_MAX + 16];
	snprintf(jobs, sizeof jobs, "%d", a->jobs);
	mkdir(a->out.buf, 0777);
	char gdir[PATH_MAX + 8];
	snprintf(gdir, sizeof gdir, "%s/gui", a->out.buf);
	mkdir(gdir, 0777);
	snprintf(logp, sizeof logp, "%s/gui/log.txt", a->out.buf);
	a->logf = fopen(logp, "w");
	char *argv[] = {a->self,	  "--build",	 mi->name, (char *)mode_name[a->mode],
			"--src",	  a->src.buf,	 "--out",  a->out.buf,
			"--jobs",	  jobs,		 "--vk-limits", a->vkdev ? "device" : "spec", NULL};
	char cmd[PATH_MAX * 3];
	size_t k = 0;
	for (int i = 0; argv[i]; i++)
		k += (size_t)snprintf(cmd + k, k < sizeof cmd ? sizeof cmd - k : 0, "%s%s", i ? " " : "", argv[i]);
	log_line(a, "");
	char head[PATH_MAX * 3 + 8];
	snprintf(head, sizeof head, "$ %s", cmd);
	log_line(a, head);
	a->fd = spawn_piped(argv, &a->pid, a->status, sizeof a->status);
	if (a->fd < 0) {
		a->pid = 0;
		return;
	}
	a->npart = 0;
	a->log.follow = 1;
	snprintf(a->status, sizeof a->status, "Building %s with %d jobs (the log is also in %s)", a->kit, a->jobs, logp);
}

static void build_stop(App *a)
{
	if (a->pid) {
		child_kill(a->pid);
		log_line(a, "== stopped by the Stop button");
	}
}

/* the build's output, or its end */
static void build_read(App *a)
{
	char buf[8192];
	ssize_t n = read(a->fd, buf, sizeof buf);
	if (n > 0) {
		log_bytes(a, buf, (size_t)n);
		return;
	}
	if (n < 0 && errno == EINTR)
		return;
	if (a->npart) {
		a->part[a->npart] = 0;
		log_line(a, a->part);
		a->npart = 0;
	}
	close(a->fd);
	a->fd = -1;
	int st = 0;
	child_wait(a->pid, &st);
	a->pid = 0;
	if (WIFEXITED(st) && WEXITSTATUS(st) == 0)
		snprintf(a->status, sizeof a->status, "Made %s/%s", a->out.buf, a->kit);
	else if (WIFSIGNALED(st))
		snprintf(a->status, sizeof a->status, "The build was stopped (signal %d)", WTERMSIG(st));
	else
		snprintf(a->status, sizeof a->status, "The build failed (exit %d): the log says where",
			 WIFEXITED(st) ? WEXITSTATUS(st) : -1);
	if (a->logf) {
		fclose(a->logf);
		a->logf = NULL;
	}
	find_kits(a);
}

/* ---- the Compiler Explorer's run of a kit: KIT --explore FILE.s ---- */

#define EXPLORE_OPT "--explore"

static void explore_choose(App *a, int i)
{
	if (i < 0 || i >= a->nkits || a->xpid)
		return;
	int was = a->kitsel;
	a->kitsel = a->kits.sel = i;
	/* the sample of the guest follows the kit, unless the program was changed */
	char *t = a->ed.n ? ed_text(&a->ed) : xstrdup("");
	if (!a->ed.n || (was != i && !strcmp(t, sample_for(was >= 0 && was < a->nkits ? a->kitmach[was] : ""))))
		ed_set(&a->ed, sample_for(a->kitmach[i]));
	free(t);
	pane_text(&a->xout, "; Translate shows here the host code the kit makes of the guest's assembly.");
	a->xout.fonts[0] = FONT_R;
}

static void explore_start(App *a)
{
	if (a->xpid || a->kitsel < 0)
		return;
	const char *kit = a->kitpaths[a->kitsel];
	char *help = NULL;
	char *hargv[] = {(char *)kit, "--help", NULL};
	run_capture(hargv, NULL, &help, NULL, 1);
	if (!help || !strstr(help, EXPLORE_OPT)) {
		char msg[PATH_MAX + 1024];
		snprintf(msg, sizeof msg,
			 "; %s\n"
			 "; has no " EXPLORE_OPT " option: its --help names none.\n"
			 ";\n"
			 "; The Compiler Explorer needs a kit built with\n"
			 "; its guest assembler and its host disassembler.\n"
			 "; Kits leave both out by default, and xspe does\n"
			 "; not have them yet. Such a kit would read\n"
			 ";   KIT " EXPLORE_OPT " FILE.s\n"
			 "; in the guest's syntax, recompile it, and write\n"
			 "; the host code it made, disassembled, on stdout.\n"
			 "; tools/gui/README.md, \"Compiler Explorer\".\n",
			 kit);
		pane_text(&a->xout, msg);
		for (int i = 0; i < a->xout.n; i++)
			a->xout.fonts[i] = FONT_R;
		snprintf(a->status, sizeof a->status, "This kit cannot translate: it was built without " EXPLORE_OPT);
		free(help);
		return;
	}
	free(help);
	snprintf(a->xfile, sizeof a->xfile, "/tmp/xspe-explore.XXXXXX");
	int fd = mkstemp(a->xfile);
	if (fd < 0) {
		snprintf(a->status, sizeof a->status, "%s: %s", a->xfile, strerror(errno));
		return;
	}
	char *t = ed_text(&a->ed);
	ssize_t w = write(fd, t, strlen(t));
	(void)w;
	close(fd);
	free(t);
	char *argv[] = {(char *)kit, EXPLORE_OPT, a->xfile, NULL};
	a->xn = 0;
	a->xfd = spawn_piped(argv, &a->xpid, a->status, sizeof a->status);
	if (a->xfd < 0) {
		a->xpid = 0;
		return;
	}
	snprintf(a->status, sizeof a->status, "Translating with %s", kit);
}

static void explore_read(App *a)
{
	char buf[8192];
	ssize_t n = read(a->xfd, buf, sizeof buf);
	if (n > 0) {
		if (a->xn + (size_t)n + 1 > a->xcap) {
			a->xcap = (a->xn + (size_t)n + 1) * 2;
			a->xbuf = xrealloc(a->xbuf, a->xcap);
		}
		memcpy(a->xbuf + a->xn, buf, (size_t)n);
		a->xn += (size_t)n;
		return;
	}
	if (n < 0 && errno == EINTR)
		return;
	close(a->xfd);
	a->xfd = -1;
	int st = 0;
	child_wait(a->xpid, &st);
	a->xpid = 0;
	unlink(a->xfile);
	if (!a->xbuf)
		a->xbuf = xmalloc(1);
	a->xbuf[a->xn] = 0;
	pane_text(&a->xout, a->xn ? a->xbuf : "; (the kit wrote nothing)");
	for (int i = 0; i < a->xout.n; i++)
		a->xout.fonts[i] = FONT_R;
	if (WIFEXITED(st) && WEXITSTATUS(st) == 0)
		snprintf(a->status, sizeof a->status, "Translated");
	else
		snprintf(a->status, sizeof a->status, "The kit refused the program (exit %d): its words are above",
			 WIFEXITED(st) ? WEXITSTATUS(st) : -1);
}

static void app_init(App *a, const char *self, const char *src, const char *machine, const char *mode)
{
	memset(a, 0, sizeof *a);
	snprintf(a->self, sizeof a->self, "%s", self);
	a->list.list = a->kits.list = 1;
	a->xout.hl = 1;
	a->list.sel = a->comp.sel = a->log.sel = a->wel.sel = a->kits.sel = a->xout.sel = -1;
	a->fd = a->xfd = -1;
	a->cur = a->kitsel = -1;
	a->jobs = ncpu();
	a->b_rescan.label = "Scan";
	a->b_rescan.tip = "Read the source tree again: its consoles and their parts";
	a->b_file.label = a->file_label;
	a->b_file.tip = "The file shown: choose another of the console's Lisp files";
	a->b_file.enabled = 1;
	a->vfiles.list = 1;
	a->vforms.list = 1;
	a->vform = -1;
	a->b_form.label = a->form_label;
	a->b_form.tip = "The form chosen: one of the file's top-level forms (also: choose a line of the text)";
	a->b_vmode.tip = "Show the chosen form as text, or as a graph (choose a symbol to go to its definition)";
	a->isalist.list = a->toc.list = 1;
	a->ientry = a->isacur = -1;
	a->b_isa.label = a->isa_label;
	a->b_isa.tip = a->isatip;
	a->b_entry.label = a->entry_label;
	a->b_entry.tip = "The entry: one of the ISA's instructions, from its contents";
	a->b_imode.tip = "Show the entry's behaviour as a graph or as its text (on the small screen: its encoding too)";
	a->b_back.label = "Back";
	a->b_back.tip = "Back to where the last definition was followed from";
	a->b_build.label = "Build";
	a->b_build.tip = "Build the kit with cc, no CMake: the log shows each command";
	a->b_stop.label = "Stop";
	a->b_stop.tip = "Stop the build: its whole process group";
	a->b_clear.label = "Clear";
	a->b_clear.tip = "Clear the log (the file <build>/gui/log.txt keeps it)";
	a->b_quit.label = "Quit";
	a->b_quit.tip = "Leave the kit builder (a build running is stopped)";
	a->view = SUB_DESC;
	a->b_console.label = a->console_label;
	a->b_console.tip = "The console: choose one from the tree's src/sys";
	a->b_kit.tip = "The kit: choose one of the kits built";
	a->b_kit.label = a->kit_label;
	a->b_console.enabled = a->b_kit.enabled = 1;
	a->b_translate.label = "Run";
	a->b_translate.tip = "Translate: the kit turns the guest's assembly into host code";
	a->b_refresh.label = "Reload";
	a->b_refresh.tip = "Look again for the kits built";
	a->angle = 0.6;
	char d[PATH_MAX];
	if (src)
		snprintf(d, sizeof d, "%s", src);
	else
		default_src(d, sizeof d);
	field_set(&a->src, d);
	for (int i = 0; i < 3; i++)
		if (mode && !strcmp(mode, mode_name[i]))
			a->mode = i;
	scan(a, machine);
	if (mode && a->cur >= 0 && a->modes_ok[0] + a->modes_ok[1] + a->modes_ok[2]) {
		for (int i = 0; i < 3; i++)
			if (!strcmp(mode, mode_name[i]) && a->modes_ok[i] && a->mode != i) {
				a->mode = i;
				describe(a);
			}
	}
	isa_init(a);
	ed_set(&a->ed, a->kitsel >= 0 ? sample_for(a->kitmach[a->kitsel]) : sample_for(""));
	explore_choose(a, a->kitsel);
	if (a->kitsel < 0)
		pane_text(&a->xout, "; No kit is built yet: build one in the Kit manager.");
}

static void canvas_size(App *a, int w, int h)
{
	free(a->cv.px);
	a->cv.w = w;
	a->cv.h = h;
	a->cv.px = xmalloc((size_t)w * (size_t)h * sizeof *a->cv.px);
	cv_noclip(&a->cv);
	/* the small UI below 760x520, whichever system shows it: DOS's 320x200, or an X11 window as small */
	draw_small(w < 760 || h < 520, a->font8);
	if (!draw_is_small())
		a->popup = NULL;
	layout(a);
}

/* ---- input ---- */

static void choose(App *a, int i)
{
	if (i < 0 || i >= a->nmach || a->pid)
		return;
	a->cur = a->list.sel = i;
	describe(a);
}

static void field_click(Field *f, int x)
{
	int c = f->scroll + (x - f->r.x - 6 + font_w(FONT_R) / 2) / font_w(FONT_R);
	f->cur = c < 0 ? 0 : c > f->len ? f->len : c;
}

static int pane_press(App *a, Pane *p, int x, int y)
{
	if (!inside(p->r, x, y))
		return 0;
	Rect up, down, trough, slider;
	sb_parts(p, &up, &down, &trough, &slider);
	int vis = visible(p);
	if (inside(up, x, y))
		p->top--, p->follow = 0;
	else if (inside(down, x, y))
		p->top++;
	else if (inside(slider, x, y)) {
		a->drag = p;
		a->drag_dy = y - slider.y;
		p->follow = 0;
	} else if (inside(trough, x, y)) {
		p->top += y < slider.y ? -vis : vis;
		p->follow = 0;
	} else if (p->list) {
		int row = p->top + (y - inner(p).y - 2) / line_h(p);
		if (row >= 0 && row < p->nrows) {
			if (p == &a->list)
				choose(a, p->rows[row].line);
			else if (p == &a->vfiles)
				viewer_open(a, a->vpaths[p->rows[row].line]);
			else if (p == &a->vforms)
				viewer_form(a, p->rows[row].line);
			else if (p == &a->isalist)
				isa_choose(a, p->rows[row].line);
			else if (p == &a->toc) {
				if (a->tocmap[p->rows[row].line] >= 0)
					isa_entry(a, a->tocmap[p->rows[row].line]);
			}
			else
				explore_choose(a, p->rows[row].line);
		}
	}
	if (p->top >= p->nrows - vis)
		p->follow = p == &a->log;
	pane_clamp(p);
	return 1;
}

static void pane_drag(App *a, int y)
{
	Pane *p = a->drag;
	Rect up, down, trough, slider;
	sb_parts(p, &up, &down, &trough, &slider);
	int range = trough.h - slider.h, vis = visible(p);
	if (range > 0 && p->nrows > vis) {
		p->top = (y - a->drag_dy - trough.y) * (p->nrows - vis) / range;
		p->follow = p == &a->log && p->top >= p->nrows - vis;
		pane_clamp(p);
	}
}

/* whether P shows: on the small screen the lists only while popped up, and one of Components and Log */
static int shown(const App *a, const Pane *p)
{
	if (a->popup)
		return p == a->popup;
	if (p == &a->list || p == &a->vfiles || p == &a->vforms || p == &a->isalist ||
	    ((p == &a->kits || p == &a->toc) && draw_is_small()))
		return 0;
	return p == &a->comp ? a->view == SUB_DESC : p == &a->log ? a->view == SUB_LOG : 1;
}

static void wheel(App *a, int x, int y, int d)
{
	Pane *pp[8] = {&a->wel, &a->list, &a->comp, &a->log, &a->kits, &a->xout, &a->vfiles, &a->vtext};
	int tabs[8] = {TAB_WELCOME, TAB_KITS, TAB_KITS, TAB_KITS, TAB_EXPLORE, TAB_EXPLORE, TAB_VIEW, TAB_VIEW};
	for (int i = 0; i < 8; i++)
		if (tabs[i] == a->tab && shown(a, pp[i]) && inside(pp[i]->r, x, y)) {
			pp[i]->top += d * 3;
			pp[i]->follow = pp[i] == &a->log && pp[i]->top >= pp[i]->nrows - visible(pp[i]);
			pane_clamp(pp[i]);
		}
	if (a->tab == TAB_ISA && !a->popup) {
		int small = draw_is_small(), graph = small ? a->imode == 1 : a->imode == 0;
		if (!small && inside(a->toc.r, x, y)) {
			a->toc.top += d * 3;
			pane_clamp(&a->toc);
		} else if (graph && inside(a->iview, x, y)) {
			a->ipany += d * 3 * (font_h(FONT_R) + 8);
			pan_clamp(&a->igraph, a->iview, &a->ipanx, &a->ipany);
		} else if (inside(a->itext.r, x, y)) {
			a->itext.top += d * 3;
			pane_clamp(&a->itext);
		}
	}
	if (a->tab == TAB_VIEW && a->vgraph && !a->popup && inside(a->gview, x, y)) {
		a->pany += d * 3 * (font_h(FONT_R) + 8);
		pan_clamp(&a->graph, a->gview, &a->panx, &a->pany);
	}
	if (a->tab == TAB_EXPLORE && !a->popup && inside(a->ed.r, x, y)) {
		a->ed.top += d * 3;
		if (a->ed.top > a->ed.n - ed_rows(&a->ed))
			a->ed.top = a->ed.n - ed_rows(&a->ed);
		if (a->ed.top < 0)
			a->ed.top = 0;
	}
}

static int button_press(App *a, Button *b, int x, int y)
{
	if (!inside(b->r, x, y) || !b->enabled)
		return 0;
	b->armed = 1;
	a->pressed = b;
	return 1;
}

/* a press in a graph: a symbol or a call's name goes to its definition, a node's marker (or any other node with a
   subtree) opens or closes its subtree, elsewhere the pointer drags the picture */
static void graph_press(App *a, Graph *g, Rect view, int *panx, int *pany, int x, int y)
{
	int tog, i = graph_hit(g, view, *panx, *pany, x, y, &tog);
	const GNode *q = i >= 0 ? &g->v[i] : NULL;
	const Sx *name = !q || !q->sx ? NULL
		       : q->kind == G_SYM && q->sx->kind == SX_SYM ? q->sx
		       : q->kind == G_CALL && q->sx->kind == SX_LIST && q->sx->n ? q->sx->kids[0]
		       : q->kind == G_CALL && q->sx->kind == SX_PREFIX && q->sx->n && q->sx->kids[0]->kind == SX_LIST
			   ? q->sx->kids[0]->kids[0]
			   : NULL;
	if (q && !tog && name && name->kind == SX_SYM) {
		viewer_jump(a, name->text);
		return;
	}
	if (q && q->nkids) {
		graph_toggle(g, i);
		pan_clamp(g, view, panx, pany);
		return;
	}
	a->gdrag = 1, a->gdx = x, a->gdy = y;
}

/* a press on the Viewer's text: its line's form chosen; on a symbol of the form chosen already, its definition */
static void text_press(App *a, int x, int y)
{
	Pane *p = &a->vtext;
	Rect in = inner(p);
	int row = p->top + (y - in.y - 2) / line_h(p);
	if (row < 0 || row >= p->nrows)
		return;
	int line = p->rows[row].line;
	int f = sx_form_at_line(a->vsx, line + 1);
	if (f < 0)
		return;
	if (f != a->vform) {
		int top = p->top;
		viewer_form(a, f);
		p->top = top; /* the text stays where it was */
		pane_clamp(p);
		return;
	}
	const char *l = p->lines[line];
	int len = (int)strlen(l), col = p->rows[row].off + (x - in.x - 4) / font_w(FONT_R);
	if (col < 0 || col >= len)
		return;
	const char *stop = " \t()'`,;\"";
	if (strchr(stop, l[col]))
		return;
	int b = col, e = col;
	while (b > 0 && !strchr(stop, l[b - 1]))
		b--;
	while (e < len && !strchr(stop, l[e]))
		e++;
	char w[128];
	snprintf(w, sizeof w, "%.*s", e - b, l + b);
	if (w[0] == ':' || w[0] == '#' || (w[0] >= '0' && w[0] <= '9'))
		return;
	viewer_jump(a, w);
}

static void press(App *a, int x, int y)
{
	a->tipon = 0;
	if (a->popup) {
		/* a row chosen closes the list, as does a press anywhere else; its scroll bar keeps it open */
		Pane *p = a->popup;
		Rect in = inner(p);
		int row = inside(in, x, y);
		if (inside(p->r, x, y))
			pane_press(a, p, x, y);
		if (row || !inside(p->r, x, y))
			a->popup = NULL;
		return;
	}
	for (int i = 0; i < NTABS; i++)
		if (inside(a->tabs[i], x, y)) {
			a->tab = i;
			a->focus = NULL;
			a->ed_focus = 0;
			if (i == TAB_EXPLORE && a->xpid == 0)
				find_kits(a), explore_choose(a, a->kitsel);
			return;
		}
	if (button_press(a, &a->b_quit, x, y))
		return;
	a->focus = NULL;
	a->ed_focus = 0;
	if (a->tab == TAB_WELCOME) {
		if (button_press(a, &a->b_rescan, x, y))
			return;
		Field *fs[2] = {&a->src, &a->out};
		for (int i = 0; i < 2; i++)
			if (inside(fs[i]->r, x, y)) {
				a->focus = fs[i];
				field_click(fs[i], x);
				return;
			}
		pane_press(a, &a->wel, x, y);
	} else if (a->tab == TAB_KITS) {
		for (int i = 0; i < NSUB; i++)
			if (inside(a->subtabs[i], x, y)) {
				a->view = i;
				return;
			}
		Button *bs[4] = {&a->b_build, &a->b_stop, &a->b_clear, &a->b_console};
		for (int i = 0; i < 4; i++)
			if (button_press(a, bs[i], x, y))
				return;
		if (a->view == SUB_CONF && a->pid == 0) {
			for (int i = 0; i < 3; i++)
				if (inside(a->radio[i], x, y) && a->modes_ok[i] && a->mode != i) {
					a->mode = i;
					describe(a);
					return;
				}
			for (int i = 0; i < 2; i++)
				if (inside(a->vkradio[i], x, y))
					a->vkdev = i;
		}
		Pane *ps[2] = {&a->comp, &a->log};
		for (int i = 0; i < 2; i++)
			if (shown(a, ps[i]) && pane_press(a, ps[i], x, y))
				break;
	} else if (a->tab == TAB_BOARD) {
		/* a part chosen: its Lisp in the Viewer */
		for (int i = 0; i < a->parts.n && i < 256; i++)
			if (a->hits[i].w && inside(a->hits[i], x, y)) {
				viewer_open(a, a->parts.v[i].file);
				return;
			}
	} else if (a->tab == TAB_ISA) {
		int small = draw_is_small();
		if (button_press(a, &a->b_isa, x, y) || button_press(a, &a->b_imode, x, y) ||
		    (small && button_press(a, &a->b_entry, x, y)))
			return;
		if (!small && pane_press(a, &a->toc, x, y))
			return;
		int graph = small ? a->imode == 1 : a->imode == 0, text = small ? a->imode == 2 : a->imode == 1;
		if (graph && cur_entry(a) && inside(a->iview, x, y))
			graph_press(a, &a->igraph, a->iview, &a->ipanx, &a->ipany, x, y);
		else if (text && cur_entry(a))
			pane_press(a, &a->itext, x, y);
	} else if (a->tab == TAB_VIEW) {
		if (button_press(a, &a->b_file, x, y) || button_press(a, &a->b_form, x, y) ||
		    button_press(a, &a->b_vmode, x, y) || button_press(a, &a->b_back, x, y))
			return;
		if (a->vgraph && a->vform >= 0) {
			if (inside(a->gview, x, y))
				graph_press(a, &a->graph, a->gview, &a->panx, &a->pany, x, y);
			return;
		}
		Rect in = inner(&a->vtext);
		if (inside(in, x, y) && a->vsx) {
			text_press(a, x, y);
			return;
		}
		pane_press(a, &a->vtext, x, y);
	} else {
		if (button_press(a, &a->b_translate, x, y) || button_press(a, &a->b_refresh, x, y) ||
		    (draw_is_small() && button_press(a, &a->b_kit, x, y)))
			return;
		if (inside(a->ed.r, x, y)) {
			a->ed_focus = 1;
			ed_click(&a->ed, x, y);
			return;
		}
		if (!(shown(a, &a->kits) && pane_press(a, &a->kits, x, y)))
			pane_press(a, &a->xout, x, y);
	}
}

static void release(App *a, int x, int y)
{
	a->drag = NULL;
	a->gdrag = 0;
	Button *b = a->pressed;
	a->pressed = NULL;
	if (!b)
		return;
	b->armed = 0;
	if (!inside(b->r, x, y))
		return;
	if (b == &a->b_rescan) {
		char want[32] = "";
		if (a->cur >= 0)
			snprintf(want, sizeof want, "%s", a->machs[a->cur].name);
		a->out_edited = 0;
		scan(a, want);
	} else if (b == &a->b_build) {
		build_start(a);
	} else if (b == &a->b_stop) {
		build_stop(a);
	} else if (b == &a->b_clear) {
		pane_clear(&a->log);
	} else if (b == &a->b_translate) {
		explore_start(a);
	} else if (b == &a->b_refresh) {
		find_kits(a);
		explore_choose(a, a->kitsel);
	} else if (b == &a->b_quit) {
		a->quit = 1;
	} else if (b == &a->b_vmode) {
		a->vgraph = !a->vgraph && a->vform >= 0;
	} else if (b == &a->b_back) {
		viewer_back(a);
	} else if (b == &a->b_imode) {
		a->imode = (a->imode + 1) % (draw_is_small() ? 3 : 2);
	} else if (b == &a->b_console || b == &a->b_kit || b == &a->b_file || b == &a->b_form || b == &a->b_isa ||
		   b == &a->b_entry) {
		/* the list pops up with the choice in sight */
		Pane *p = b == &a->b_console ? &a->list
			: b == &a->b_kit     ? &a->kits
			: b == &a->b_file    ? &a->vfiles
			: b == &a->b_form    ? &a->vforms
			: b == &a->b_isa     ? &a->isalist
					     : &a->toc;
		a->popup = p;
		p->top = p->sel - visible(p) / 2;
		pane_clamp(p);
	}
}

static void key(App *a, int ks, const char *text, int n)
{
	if (ks == K_ESCAPE) {
		a->popup = NULL;
		a->focus = NULL;
		a->ed_focus = 0;
		return;
	}
	if (a->ed_focus && a->tab == TAB_EXPLORE) {
		ed_key(&a->ed, ks, text, n);
		return;
	}
	Field *f = a->focus;
	if (!f) {
		if (a->tab == TAB_KITS && (ks == K_UP || ks == K_DOWN))
			choose(a, a->cur + (ks == K_UP ? -1 : 1));
		else if (a->tab == TAB_EXPLORE && (ks == K_UP || ks == K_DOWN))
			explore_choose(a, a->kitsel + (ks == K_UP ? -1 : 1));
		else if (a->tab == TAB_ISA && (ks == K_UP || ks == K_DOWN) && a->isa.n) {
			/* the next or the last entry */
			int i = a->ientry + (ks == K_UP ? -1 : 1);
			if (i >= 0 && i < a->isa.n) {
				isa_entry(a, i);
				int r = 0;
				while (r < a->toc.nrows && a->toc.rows[r].line < a->toc.sel)
					r++;
				if (r < a->toc.top || r >= a->toc.top + visible(&a->toc))
					a->toc.top = r - visible(&a->toc) / 2;
				pane_clamp(&a->toc);
			}
		} else if (a->tab == TAB_VIEW && a->vgraph && (ks == K_UP || ks == K_DOWN || ks == K_LEFT || ks == K_RIGHT ||
							     ks == K_PGUP || ks == K_PGDN)) {
			int st = font_h(FONT_R) * 3;
			a->panx += ks == K_LEFT ? -st : ks == K_RIGHT ? st : 0;
			a->pany += ks == K_UP ? -st : ks == K_DOWN ? st : ks == K_PGUP ? -a->gview.h : ks == K_PGDN ? a->gview.h : 0;
			pan_clamp(&a->graph, a->gview, &a->panx, &a->pany);
		} else if (a->tab == TAB_KITS && ks == K_RETURN)
			build_start(a);
		else if (a->tab == TAB_EXPLORE && ks == K_RETURN)
			explore_start(a);
		else if (a->tab == TAB_KITS && (ks == K_PGUP || ks == K_PGDN)) {
			a->log.top += (ks == K_PGUP ? -1 : 1) * visible(&a->log);
			a->log.follow = a->log.top >= a->log.nrows - visible(&a->log);
			pane_clamp(&a->log);
		}
		return;
	}
	switch (ks) {
	case K_LEFT: f->cur -= f->cur > 0; return;
	case K_RIGHT: f->cur += f->cur < f->len; return;
	case K_HOME: f->cur = 0; return;
	case K_END: f->cur = f->len; return;
	case K_BACKSPACE:
		if (f->cur > 0) {
			memmove(f->buf + f->cur - 1, f->buf + f->cur, (size_t)(f->len - f->cur + 1));
			f->cur--, f->len--;
		}
		break;
	case K_DELETE:
		if (f->cur < f->len) {
			memmove(f->buf + f->cur, f->buf + f->cur + 1, (size_t)(f->len - f->cur));
			f->len--;
		}
		break;
	case K_RETURN:
	case K_TAB:
		a->focus = NULL;
		if (f == &a->src && a->pid == 0) {
			a->out_edited = 0;
			scan(a, a->cur >= 0 ? a->machs[a->cur].name : NULL);
		}
		return;
	default:
		for (int i = 0; i < n; i++)
			if ((unsigned char)text[i] >= 32 && text[i] != 127 && f->len < (int)sizeof f->buf - 1) {
				memmove(f->buf + f->cur + 1, f->buf + f->cur, (size_t)(f->len - f->cur + 1));
				f->buf[f->cur++] = text[i];
				f->len++;
			}
		break;
	}
	if (f == &a->out)
		a->out_edited = 1;
}

/* ---- X11 ---- */

static double now(void)
{
	struct timeval tv;
	gettimeofday(&tv, NULL);
	return (double)tv.tv_sec + tv.tv_usec / 1e6;
}

static int readable(int fd)
{
	fd_set r;
	FD_ZERO(&r);
	FD_SET(fd, &r);
	struct timeval tv = {0, 0};
	return select(fd + 1, &r, NULL, NULL, &tv) > 0;
}

static void graph_drag(App *a, int x, int y)
{
	int *px = &a->panx, *py = &a->pany;
	Graph *g = &a->graph;
	Rect v = a->gview;
	if (a->tab == TAB_ISA)
		px = &a->ipanx, py = &a->ipany, g = &a->igraph, v = a->iview;
	*px -= x - a->gdx, *py -= y - a->gdy;
	a->gdx = x, a->gdy = y;
	pan_clamp(g, v, px, py);
}

/* one event of the screen's */
static int on_event(App *a, const Ev *e)
{
	switch (e->type) {
	case EV_EXPOSE: return 1;
	case EV_RESIZE:
		if (e->w != a->cv.w || e->h != a->cv.h)
			canvas_size(a, e->w, e->h);
		return 1;
	case EV_PRESS: press(a, e->x, e->y); return 1;
	case EV_RELEASE: release(a, e->x, e->y); return 1;
	case EV_WHEEL: wheel(a, e->x, e->y, e->dir); return 1;
	case EV_MOTION:
		a->mx = e->x, a->my = e->y, a->moved = now();
		if (a->tipon) {
			a->tipon = 0;
			return 1;
		}
		if (a->drag) {
			pane_drag(a, e->y);
			return 1;
		}
		if (a->gdrag) {
			graph_drag(a, e->x, e->y);
			return 1;
		}
		if (a->pressed) {
			int in = inside(a->pressed->r, e->x, e->y);
			if (in != a->pressed->armed) {
				a->pressed->armed = in;
				return 1;
			}
		}
		return 0;
	case EV_KEY: key(a, e->key, e->text, e->ntext); return 1;
	case EV_QUIT: a->quit = 1; return 0;
	}
	return 0;
}

/* the window, on X11 (xwin.c) or on DOS's VGA screen (vga.c) */
static int run_window(App *a)
{
	int w = 1100, h = 760;
	Plat *p = plat_open(&w, &h, "xspe kit builder");
	if (!p)
		return 1;
	a->font8 = plat_font8(p);
	canvas_size(a, w, h);
	/* the children (the build, the kits) do not keep the display's connection */
	if (plat_fd(p) >= 0)
		fcntl(plat_fd(p), F_SETFD, FD_CLOEXEC);
	int dirty = 1;
	double last = now();
	Ev ev;
	while (!a->quit) {
		/* the events there are now, then one picture of them */
		while (plat_wait(p, NULL, 0, 0, &ev, NULL) > 0)
			dirty |= on_event(a, &ev);
		if (a->quit)
			break;
		if (dirty) {
			draw(a);
			plat_present(p, &a->cv, (Rect){0, 0, a->cv.w, a->cv.h});
			dirty = 0;
		}
		/* the Welcome tab turns the spacecraft: a picture every 40 ms while it shows */
		int anim = a->tab == TAB_WELCOME && plat_visible(p);
		int fds[2] = {a->fd, a->xfd}, ready[2] = {0, 0};
		/* a tooltip waits for the pointer to rest 0.7 s */
		int wait = anim ? 40 : -1;
		if (!a->tipon && hit_tip(a, a->mx, a->my)) {
			int left = (int)((a->moved + 0.7 - now()) * 1000) + 1;
			if (left < 1)
				left = 1;
			if (wait < 0 || left < wait)
				wait = left;
		}
		int r = plat_wait(p, fds, 2, wait, &ev, ready);
		if (r < 0)
			break;
		if (r > 0)
			dirty |= on_event(a, &ev);
		if (!a->tipon && now() - a->moved >= 0.7 && hit_tip(a, a->mx, a->my))
			a->tipon = 1, dirty = 1;
		if (anim) {
			double t = now();
			if (t - last >= 0.035) {
				a->angle += (t - last) * 0.35;
				last = t;
				if (!dirty) {
					voyager_draw(&a->cv, a->voy, a->angle);
					plat_present(p, &a->cv, a->voy);
				}
			}
		} else {
			last = now();
		}
		if (ready[0] && a->fd >= 0) {
			/* all the output there is now, then one picture of it */
			do
				build_read(a);
			while (a->fd >= 0 && readable(a->fd));
			dirty = 1;
		}
		if (ready[1] && a->xfd >= 0) {
			do
				explore_read(a);
			while (a->xfd >= 0 && readable(a->xfd));
			dirty = 1;
		}
	}
	int st;
	if (a->pid) {
		child_kill(a->pid);
		child_wait(a->pid, &st);
	}
	if (a->xpid) {
		child_kill(a->xpid);
		child_wait(a->xpid, &st);
	}
	plat_close(p);
	return 0;
}

/* ---- without a window ---- */

static int shot(App *a, const char *path, const char *logfile, int w, int h, int tab, double angle, int translate,
		int vga, int popup)
{
	a->tab = tab;
	a->angle = angle;
	canvas_size(a, w, h);
	if (translate) {
		/* the Translate button pressed, and its run waited for */
		explore_start(a);
		while (a->xfd >= 0)
			explore_read(a);
	}
	if (logfile) {
		FILE *f = fopen(logfile, "r");
		if (!f) {
			perror(logfile);
			return 1;
		}
		char buf[8192];
		size_t n;
		while ((n = fread(buf, 1, sizeof buf, f)) > 0)
			log_bytes(a, buf, n);
		fclose(f);
		a->log.follow = 1;
		pane_clamp(&a->log);
	}
	if (popup && tab != TAB_WELCOME && tab != TAB_BOARD) {
		/* the option menu pressed: the list it pops up */
		Button *b = tab == TAB_KITS ? &a->b_console : tab == TAB_VIEW ? &a->b_file : tab == TAB_ISA ? &a->b_isa : &a->b_kit;
		a->pressed = b;
		release(a, b->r.x, b->r.y);
	}
	if (logfile)
		a->view = SUB_LOG;
	draw(a);
	if (vga)
		cv_quantize(&a->cv);
	if (cv_write_ppm(&a->cv, path)) {
		perror(path);
		return 1;
	}
	return 0;
}

static void usage(FILE *f)
{
	fprintf(f,
		"usage: gui [--src DIR]                       the window (X11)\n"
		"       gui --build MACHINE [MODE] [--src DIR] [--out DIR] [--jobs N] [--vk-limits spec|device]\n"
		"           [--configure-only] [-D NAME=VALUE]...  build kit.<console>.<model>.<mode> without CMake\n"
		"       gui --list [--src DIR]                 the consoles and their modes\n"
		"       gui --describe MACHINE [MODE] [--src DIR]\n"
		"       gui --shot FILE.ppm [--tab welcome|kits|explore] [--angle RAD] [--machine M] [--mode M]\n"
		"           [--kit PATH] [--translate]          (the explorer's kit, and its Translate pressed)\n"
		"           [--log FILE] [--size WxH] [--vga] [--popup] [--sub config|info|log] [--open FILE]\n"
		"           [--tip X,Y] [--src DIR]  the window drawn into a PPM file, no display (--vga: DOS's\n"
		"           320x200 screen; --popup: the tab's option menu open; --sub: the Kit manager's sub-tab;\n"
		"           --open: a file under src/ in the Viewer; --tip: the tooltip for the point X,Y)\n"
		"       gui -P SCRIPT | -E COMMAND...          the build's own `cmake -P` and `cmake -E`\n"
		"The source tree is --src, else the working folder or one above it that has src/sys, else the tree the\n"
		"GUI was built in. The build folder is --out, else SRC/build-kit/MACHINE.MODE.\n");
}

int main(int argc, char **argv)
{
	char self[PATH_MAX];
	self_path(argv[0], self, sizeof self);
	if (argc > 1 && argv[1][0] == '-' && strchr("DPE", argv[1][1]) && argv[1][1])
		return cmk_main(argc, argv, self);
	const char *src = NULL, *out = NULL, *machine = NULL, *mode = NULL, *vk = "spec", *shotp = NULL,
		   *logp = NULL;
	int jobs = 0, cfg = 0, list = 0, desc = 0, build = 0, w = 1100, h = 760, ndefs = 0, tab = 0, translate = 0;
	double angle = 0.6;
	int vga = 0, popup = 0, sub = -1, tipx = -1, tipy = -1;
	const char *openp = NULL, *formp = NULL, *isalist = NULL, *isap = NULL, *insnp = NULL;
	int imode = -1;
	const char *optfmt = NULL;
	int vkset = 0; /* 1: --vk-limits given */
	int graph = 0, nclick = 0, clicks[16];
	const char *kitarg = NULL;
	const char **defs = calloc((size_t)argc + 1, sizeof *defs);
	for (int i = 1; i < argc; i++) {
		const char *s = argv[i];
		int more = i + 1 < argc;
		if (!strcmp(s, "--help") || !strcmp(s, "-h")) {
			usage(stdout);
			return 0;
		} else if (!strcmp(s, "--src") && more) {
			src = argv[++i];
		} else if (!strcmp(s, "--out") && more) {
			out = argv[++i];
		} else if (!strcmp(s, "--jobs") && more) {
			jobs = atoi(argv[++i]);
		} else if (!strcmp(s, "--vk-limits") && more) {
			vk = argv[++i];
			vkset = 1;
		} else if (!strncmp(s, "-D", 2) && (s[2] || more)) {
			const char *d = s[2] ? s + 2 : argv[++i];
			if (!strchr(d, '=')) {
				fprintf(stderr, "gui: -D wants NAME=VALUE, not %s\n", d);
				return 2;
			}
			defs[ndefs++] = d;
		} else if (!strcmp(s, "--configure-only")) {
			cfg = 1;
		} else if (!strcmp(s, "--list")) {
			list = 1;
		} else if (!strcmp(s, "--isa-list") && more) {
			isalist = argv[++i];
		} else if ((!strcmp(s, "--build") || !strcmp(s, "--describe")) && more) {
			*(s[2] == 'b' ? &build : &desc) = 1;
			machine = argv[++i];
			if (i + 1 < argc && argv[i + 1][0] != '-')
				mode = argv[++i];
		} else if (!strcmp(s, "--shot") && more) {
			shotp = argv[++i];
		} else if (!strcmp(s, "--machine") && more) {
			machine = argv[++i];
		} else if (!strcmp(s, "--mode") && more) {
			mode = argv[++i];
		} else if (!strcmp(s, "--tab") && more) {
			const char *t = argv[++i];
			tab = !strcmp(t, "kits") ? TAB_KITS
			    : !strcmp(t, "board") ? TAB_BOARD
			    : !strcmp(t, "explore") ? TAB_EXPLORE
			    : !strcmp(t, "view") ? TAB_VIEW
			    : !strcmp(t, "isa") ? TAB_ISA : TAB_WELCOME;
		} else if (!strcmp(s, "--translate")) {
			translate = 1;
		} else if (!strcmp(s, "--kit") && more) {
			kitarg = argv[++i];
		} else if (!strcmp(s, "--angle") && more) {
			angle = atof(argv[++i]);
		} else if (!strcmp(s, "--log") && more) {
			logp = argv[++i];
		} else if (!strcmp(s, "--popup")) {
			popup = 1;
		} else if (!strcmp(s, "--sub") && more) {
			const char *t = argv[++i];
			sub = !strcmp(t, "config") ? SUB_CONF : !strcmp(t, "log") ? SUB_LOG : SUB_DESC;
		} else if (!strcmp(s, "--open") && more) {
			openp = argv[++i];
		} else if (!strcmp(s, "--options") && more) {
			/* --options MACHINE [MODE] [--format lh|gui] */
			build = 1;
			machine = argv[++i];
			if (i + 1 < argc && argv[i + 1][0] != '-')
				mode = argv[++i];
			optfmt = optfmt ? optfmt : "lh";
			vkset = vkset ? vkset : 2;
		} else if (!strcmp(s, "--format") && more) {
			optfmt = argv[++i];
		} else if (!strcmp(s, "--isa") && more) {
			isap = argv[++i];
		} else if (!strcmp(s, "--insn") && more) {
			insnp = argv[++i];
		} else if (!strcmp(s, "--imode") && more) {
			imode = atoi(argv[++i]);
		} else if (!strcmp(s, "--form") && more) {
			formp = argv[++i];
		} else if (!strcmp(s, "--click") && more) {
			/* a press and its release at X,Y after the rest is set up (up to 8, in turn) */
			if (nclick < 8 && sscanf(argv[++i], "%d,%d", &clicks[2 * nclick], &clicks[2 * nclick + 1]) == 2)
				nclick++;
		} else if (!strcmp(s, "--graph")) {
			graph = 1;
		} else if (!strcmp(s, "--tip") && more) {
			if (sscanf(argv[++i], "%d,%d", &tipx, &tipy) != 2) {
				fprintf(stderr, "gui: --tip wants X,Y\n");
				return 2;
			}
		} else if (!strcmp(s, "--vga")) {
			/* DOS's screen: 320x200, the 8x8 letters (font.h's stand-in), the 256 colours */
			vga = 1, w = 320, h = 200;
		} else if (!strcmp(s, "--size") && more) {
			if (sscanf(argv[++i], "%dx%d", &w, &h) != 2 || w < 320 || h < 200) {
				fprintf(stderr, "gui: --size wants WxH, at least 320x200\n");
				return 2;
			}
		} else {
			fprintf(stderr, "gui: %s is not an option here\n", s);
			usage(stderr);
			return 2;
		}
	}
	char srcbuf[PATH_MAX], outbuf[PATH_MAX];
	if (src) {
		if (!realpath(src, srcbuf)) {
			fprintf(stderr, "gui: %s: %s\n", src, strerror(errno));
			return 1;
		}
	} else {
		default_src(srcbuf, sizeof srcbuf);
	}
	if (list || desc || build) {
		if (!is_tree(srcbuf)) {
			fprintf(stderr, "gui: %s is not an xspe source tree (no CMakeLists.txt and src/sys): give --src\n",
				srcbuf);
			return 1;
		}
	}
	if (isalist) {
		/* the ISA tab's reading, as text: each ISA, its entries and how many are read; or one ISA's entries */
		char(*names)[32];
		int n = isa_names(srcbuf, &names);
		for (int i = 0; i < n; i++) {
			if (strcmp(isalist, "all") && strcmp(isalist, names[i]))
				continue;
			Isa isa;
			isa_load(srcbuf, names[i], &isa);
			printf("%-8s %5d entries %5d read  %s\n", names[i], isa.n, isa.nread, isa.unread);
			if (strcmp(isalist, "all")) {
				printf("  %s\n", isa.notes);
				for (int k = 0; k < isa.n; k++)
					printf("  %s %s:%d [%s] %s%s\n", isa.v[k].name, isa.files[isa.v[k].file], isa.v[k].line,
					       isa.v[k].section, isa.v[k].enc[0] ? isa.v[k].enc : "UNREAD: ", isa.v[k].unread);
			}
			isa_free(&isa);
		}
		free(names);
		return 0;
	}
	if (list) {
		MachInfo *ms;
		int n = mach_list(srcbuf, &ms);
		for (int i = 0; i < n; i++) {
			char modes[16] = "";
			for (int k = 0; k < ms[i].nmodes; k++)
				snprintf(modes + strlen(modes), sizeof modes - strlen(modes), "%s%s", k ? "," : "",
					 ms[i].modes[k]);
			int sk = ms[i].refused[0] && !strstr(ms[i].title, "skeleton");
			printf("%-10s %-12s %s%s\n", ms[i].name, modes, ms[i].title, sk ? " (a skeleton)" : "");
		}
		free(ms);
		return 0;
	}
	if (desc) {
		char kit[256];
		char *t = mach_describe(srcbuf, machine, mode, kit, sizeof kit, NULL);
		fputs(t ? t : "", stdout);
		free(t);
		return kit[0] ? 0 : 1;
	}
	if (build) {
		if (!mode) {
			MachInfo *ms;
			int n = mach_list(srcbuf, &ms);
			static char first[4] = "hle";
			for (int i = 0; i < n; i++)
				if (!strcmp(ms[i].name, machine))
					snprintf(first, sizeof first, "%s", ms[i].modes[0]);
			free(ms);
			mode = first;
		}
		if (!out) {
			default_out(srcbuf, machine, mode, outbuf, sizeof outbuf);
			out = outbuf;
		} else {
			snprintf(outbuf, sizeof outbuf, "%s", out);
			if (out[0] != '/') {
				char cwd[PATH_MAX];
				if (getcwd(cwd, sizeof cwd))
					snprintf(outbuf, sizeof outbuf, "%s/%s", cwd, out);
			}
			out = outbuf;
		}
		setvbuf(stdout, NULL, _IOLBF, 0);
		BuildOpts o = {srcbuf, out, machine, mode, optfmt && vkset != 1 ? NULL : vk, self, jobs > 0 ? jobs : ncpu(),
			       cfg, defs};
		return optfmt ? kit_options(&o, optfmt) : kit_build(&o);
	}
	App *a = calloc(1, sizeof *a);
	app_init(a, self, srcbuf, machine, mode);
	for (int i = 0; kitarg && i < a->nkits; i++)
		if (strstr(a->kitpaths[i], kitarg))
			explore_choose(a, i);
	if (sub >= 0)
		a->view = sub;
	if (openp || formp || graph || isap || insnp || tab == TAB_ISA)
		canvas_size(a, w, h); /* the Viewer's graph is made for its room */
	if (isap || insnp || tab == TAB_ISA)
		isa_show(a, isap, insnp);
	if (imode >= 0)
		a->imode = imode;
	if (openp)
		viewer_open(a, openp);
	if (formp) {
		/* the form named FORMP (its second element), or the one on line FORMP */
		for (int i = 0; i < sx_count(a->vsx); i++) {
			const Sx *x = sx_form(a->vsx, i);
			char n[128] = "";
			if (x->kind == SX_LIST && x->n > 1)
				sx_name(x->kids[1], n, sizeof n);
			if (!strcasecmp(n, formp) || atoi(formp) == x->line) {
				viewer_form(a, i);
				break;
			}
		}
	}
	if (graph)
		a->vgraph = a->vform >= 0;
	if (nclick) {
		a->tab = tab;
		for (int i = 0; i < nclick; i++) {
			press(a, clicks[2 * i], clicks[2 * i + 1]);
			release(a, clicks[2 * i], clicks[2 * i + 1]);
		}
		tab = a->tab;
	}
	if (tipx >= 0)
		a->mx = tipx, a->my = tipy, a->tipon = 1;
	if (shotp)
		return shot(a, shotp, logp, w, h, tab, angle, translate, vga, popup);
	signal(SIGPIPE, SIG_IGN);
	return run_window(a);
}
