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
	int ncols, top, follow, sel, list, hl; /* hl: assembly, in the highlighter's colours */
} Pane;

typedef struct {
	Rect r;
	const char *label;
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

static void hl_text(Canvas *c, int x, int y, const char *line, int off, int n);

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
		if (p->hl) {
			hl_text(c, in.x + 4, y, p->lines[rw.line], rw.off, rw.len);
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
static void hl_text(Canvas *c, int x, int y, const char *line, int off, int n)
{
	int len = (int)strlen(line);
	uint32_t *col = xmalloc((size_t)(len + 1) * sizeof *col);
	unsigned char *bold = xmalloc((size_t)len + 1);
	asm_colour(line, len, col, bold);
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
			hl_text(c, in.x + 4, in.y + 2 + k * ed_lh(), l, e->left, cols + 1);
	}
	if (focus && e->cy >= e->top && e->cy < e->top + rows)
		cv_fill(c, in.x + 4 + (e->cx - e->left) * w - 1, in.y + 2 + (e->cy - e->top) * ed_lh(), 2, font_h(FONT_R),
			C_TEXT);
	cv_noclip(c);
}

/* ---- the application ---- */

enum { TAB_WELCOME, TAB_KITS, TAB_EXPLORE, NTABS };
static const char *const tab_name[NTABS] = {"Welcome", "Kit manager", "Compiler Explorer"};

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
	Rect f_console, f_mode, f_comp, f_log, radio[3], vkradio[2];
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
	Button b_console, b_kit, b_vcomp, b_vlog, b_vboard;
	MachParts parts; /* the chosen machine's board (board.c) */
	Rect f_board;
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
static const char *vk_label(void) { return draw_is_small() ? "VK:" : "Vulkan limits:"; }
static const char *vk_text(int i) { return i ? (draw_is_small() ? "dev" : "device") : "spec"; }

/* the small screen's own UI (DOS's 320x200, or an X11 window as small): 8x8 letters, margins of a few dots,
   shorter words, option menus in place of the lists, one pane at a time */
/* a button's width for its words on the small screen; DEF: the default one, with its ring */
static int bw(const Button *b, int def) { return text_width(b->label, -1, FONT_B) + 8 + (def ? 2 * (BV + 1) : 0); }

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

	/* Kit manager: no frames. The console is an option menu whose list pops up over the page; the modes in one
	   row; Components and Log share one pane, the switch above it choosing; the buttons under it */
	int y = P.y, lw = text_width("Console:", -1, FONT_B) + 4;
	a->b_console.r = (Rect){P.x + lw, y, P.w - lw, bh};
	a->list.r = (Rect){P.x + lw + BV, y + bh, P.w - lw - 2 * BV, P.y + P.h - y - bh - BV};
	y += bh + g;
	int rrx = P.x + text_width("Mode:", -1, FONT_B) + 4;
	for (int i = 0; i < 3; i++) {
		a->radio[i] = (Rect){rrx, y, 16 + text_width(mode_text(i), -1, FONT_R), bh};
		rrx += a->radio[i].w + 2;
	}
	rrx += text_width(vk_label(), -1, FONT_B) + 8;
	for (int i = 0; i < 2; i++) {
		a->vkradio[i] = (Rect){rrx, y, 16 + text_width(vk_text(i), -1, FONT_R), bh};
		rrx += a->vkradio[i].w + 2;
	}
	y += bh + g;
	a->b_vcomp.r = (Rect){P.x, y, bw(&a->b_vcomp, 0), bh};
	a->b_vboard.r = (Rect){P.x + a->b_vcomp.r.w + 2, y, bw(&a->b_vboard, 0), bh};
	a->b_vlog.r = (Rect){a->b_vboard.r.x + a->b_vboard.r.w + 2, y, bw(&a->b_vlog, 0), bh};
	y += bh + 1;
	int kby = P.y + P.h - bh, x = P.x;
	a->comp.r = a->log.r = (Rect){P.x, y, P.w, kby - g - y};
	Button *row[3] = {&a->b_build, &a->b_stop, &a->b_clear};
	for (int i = 0; i < 3; i++) {
		int w = bw(row[i], i == 0);
		row[i]->r = (Rect){x, kby, w, bh};
		x += w + 2;
	}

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
		int w = text_width(tab_name[i], -1, FONT_B) + 28;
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

	/* Kit manager */
	int ky = P.y;
	int kby = P.y + P.h - bh - 6;
	a->b_build.r = (Rect){P.x, kby, 96, bh + 6};
	a->b_stop.r = (Rect){P.x + 104, kby + 3, 80, bh};
	a->b_clear.r = (Rect){P.x + 192, kby + 3, 96, bh};
	int logh = (kby - 8 - ky) * 2 / 5;
	a->f_log = (Rect){P.x, kby - 8 - logh, P.w, logh};
	int mainh = a->f_log.y - 6 - ky;
	int cw = P.w / 3 < 330 ? P.w / 3 : 330;
	a->f_console = (Rect){P.x, ky, cw, mainh};
	int x0 = P.x + cw + m;
	a->f_mode = (Rect){x0, ky, P.x + P.w - x0, fb + bh + 12};
	int rrx = x0 + 14, ry = ky + fb + 4;
	for (int i = 0; i < 3; i++) {
		a->radio[i] = (Rect){rrx, ry, 30 + text_width(mode_text(i), -1, FONT_R), bh};
		rrx += a->radio[i].w + 12;
	}
	rrx += text_width("Vulkan limits:", -1, FONT_B) + 24;
	static const char *const vk[2] = {"spec", "device"};
	for (int i = 0; i < 2; i++) {
		a->vkradio[i] = (Rect){rrx, ry, 30 + text_width(vk[i], -1, FONT_R), bh};
		rrx += a->vkradio[i].w + 8;
	}
	int cy = a->f_mode.y + a->f_mode.h + 6;
	/* the components' words on the left, the board's picture on the right */
	int cwid = (P.x + P.w - x0) * 3 / 5;
	a->f_comp = (Rect){x0, cy, cwid, a->f_log.y - 6 - cy};
	a->f_board = (Rect){x0 + cwid + m, cy, P.x + P.w - x0 - cwid - m, a->f_log.y - 6 - cy};
	a->list.r = frame_inside(a->f_console);
	a->comp.r = frame_inside(a->f_comp);
	a->log.r = frame_inside(a->f_log);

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
	Pane *pp[] = {&a->wel, &a->list, &a->comp, &a->log, &a->kits, &a->xout};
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
static void draw_tabs(App *a)
{
	Canvas *c = &a->cv;
	cv_fill(c, a->page.x, a->page.y, a->page.w, a->page.h, C_BG);
	cv_shadow(c, a->page, BV, 1);
	for (int i = 0; i < NTABS; i++) {
		Rect t = a->tabs[i];
		int on = i == a->tab;
		if (!on)
			t = (Rect){t.x, t.y + 3, t.w, t.h - 3};
		cv_fill(c, t.x, t.y, t.w, t.h + (on ? 2 : 0), on ? C_BG : 0xb4b4b4);
		cv_fill(c, t.x, t.y, t.w - 1, 2, C_TOP);
		cv_fill(c, t.x, t.y, 2, t.h + (on ? 2 : 0), C_TOP);
		cv_fill(c, t.x + t.w - 2, t.y + 1, 2, t.h - 1 + (on ? 2 : 0), C_BOTTOM);
		int tw = text_width(tab_name[i], -1, FONT_B);
		cv_text(c, t.x + (t.w - tw) / 2, t.y + (t.h - font_h(FONT_B)) / 2 + 1, tab_name[i], -1, FONT_B,
			on ? C_TEXT : 0x303030);
	}
}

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

/* a switch's button: pressed in while it is the one chosen */
static void draw_toggle(Canvas *c, Button *b, int on)
{
	int armed = b->armed;
	b->armed = armed || on;
	draw_button(c, b, 0);
	b->armed = armed;
}

/* a label beside the control at R, on its line */
static void draw_label(Canvas *c, Rect r, const char *s)
{
	cv_text(c, r.x - text_width(s, -1, FONT_B) - 4, r.y + (r.h - font_h(FONT_B)) / 2, s, -1, FONT_B, C_TEXT);
}

static void draw_kits_small(App *a)
{
	Canvas *c = &a->cv;
	if (a->cur >= 0)
		snprintf(a->console_label, sizeof a->console_label, "%s - %s", a->machs[a->cur].name,
			 a->machs[a->cur].title);
	else
		snprintf(a->console_label, sizeof a->console_label, "(no console)");
	a->b_console.enabled = a->pid == 0;
	draw_label(c, a->b_console.r, "Console:");
	draw_option(c, &a->b_console);
	draw_label(c, a->radio[0], "Mode:");
	for (int i = 0; i < 3; i++)
		draw_radio(c, a->radio[i], mode_text(i), a->mode == i, a->modes_ok[i] && a->pid == 0);
	draw_label(c, a->vkradio[0], vk_label());
	draw_radio(c, a->vkradio[0], vk_text(0), !a->vkdev, a->pid == 0);
	draw_radio(c, a->vkradio[1], vk_text(1), a->vkdev, a->pid == 0);
	draw_toggle(c, &a->b_vcomp, a->view == 0);
	draw_toggle(c, &a->b_vboard, a->view == 2);
	draw_toggle(c, &a->b_vlog, a->view == 1);
	if (a->view == 2) {
		Rect r = a->comp.r;
		cv_shadow(c, r, BV, 0);
		board_draw(c, (Rect){r.x + BV, r.y + BV, r.w - 2 * BV, r.h - 2 * BV}, &a->parts);
	} else {
		draw_pane(c, a->view ? &a->log : &a->comp, 1);
	}
	a->b_build.enabled = a->pid == 0 && a->cur >= 0 && !a->machs[a->cur].refused[0] && a->modes_ok[a->mode];
	a->b_stop.enabled = a->pid != 0;
	a->b_clear.enabled = 1;
	draw_button(c, &a->b_build, 1);
	draw_button(c, &a->b_stop, 0);
	draw_button(c, &a->b_clear, 0);
	int sx = a->b_clear.r.x + a->b_clear.r.w + 4;
	cv_clip(c, (Rect){sx, a->b_clear.r.y, a->page.x + a->page.w - 4 - sx, a->b_clear.r.h});
	cv_text(c, sx, a->b_clear.r.y + (a->b_clear.r.h - font_h(FONT_R)) / 2, a->kit, -1, FONT_R, C_TEXT);
	cv_noclip(c);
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

static void draw_kits(App *a)
{
	Canvas *c = &a->cv;
	int fb = font_h(FONT_B);
	if (draw_is_small()) {
		draw_kits_small(a);
		return;
	}
	char title[64];
	snprintf(title, sizeof title, "Console (%d)", a->nmach);
	cv_frame(c, a->f_console, title);
	cv_frame(c, a->f_mode, "Mode");
	cv_frame(c, a->f_comp, "Components");
	cv_frame(c, a->f_board, "Board");
	Rect bi = frame_inside(a->f_board);
	cv_shadow(c, bi, BV, 0);
	board_draw(c, (Rect){bi.x + BV, bi.y + BV, bi.w - 2 * BV, bi.h - 2 * BV}, &a->parts);
	cv_frame(c, a->f_log, "Log");
	draw_pane(c, &a->list, a->pid == 0);
	draw_pane(c, &a->comp, 1);
	draw_pane(c, &a->log, 1);
	for (int i = 0; i < 3; i++)
		draw_radio(c, a->radio[i], mode_text(i), a->mode == i, a->modes_ok[i] && a->pid == 0);
	Rect v = a->vkradio[0];
	cv_text(c, v.x - text_width(vk_label(), -1, FONT_B) - (draw_is_small() ? 6 : 10), v.y + (v.h - fb) / 2,
		vk_label(), -1, FONT_B, C_TEXT);
	draw_radio(c, a->vkradio[0], vk_text(0), !a->vkdev, a->pid == 0);
	draw_radio(c, a->vkradio[1], vk_text(1), a->vkdev, a->pid == 0);
	a->b_build.enabled = a->pid == 0 && a->cur >= 0 && !a->machs[a->cur].refused[0] && a->modes_ok[a->mode];
	a->b_stop.enabled = a->pid != 0;
	a->b_clear.enabled = 1;
	draw_button(c, &a->b_build, 1);
	draw_button(c, &a->b_stop, 0);
	draw_button(c, &a->b_clear, 0);
	int sx = a->b_clear.r.x + a->b_clear.r.w + (draw_is_small() ? 4 : 16);
	cv_clip(c, (Rect){sx, a->b_clear.r.y, a->page.x + a->page.w - 4 - sx, a->b_clear.r.h});
	cv_text(c, sx, a->b_clear.r.y + (a->b_clear.r.h - fb) / 2, a->kit[0] ? a->kit : "", -1, FONT_B, C_TEXT);
	cv_noclip(c);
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
	a->view = 1; /* the small screen shows the log while it builds */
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
	a->b_rescan.label = "Rescan";
	a->b_build.label = "Build";
	a->b_stop.label = "Stop";
	a->b_clear.label = "Clear log";
	a->b_quit.label = "Quit";
	a->b_console.label = a->console_label;
	a->b_kit.label = a->kit_label;
	a->b_vcomp.label = "Components";
	a->b_vlog.label = "Log";
	a->b_vboard.label = "Board";
	a->b_vboard.enabled = 1;
	a->b_console.enabled = a->b_kit.enabled = a->b_vcomp.enabled = a->b_vlog.enabled = 1;
	a->b_translate.label = "Translate";
	a->b_refresh.label = "Refresh";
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
	if (!draw_is_small())
		return 1;
	if (p == &a->list || p == &a->kits)
		return 0;
	return p == &a->comp ? a->view == 0 : p == &a->log ? a->view == 1 : 1;
}

static void wheel(App *a, int x, int y, int d)
{
	Pane *pp[6] = {&a->wel, &a->list, &a->comp, &a->log, &a->kits, &a->xout};
	int tabs[6] = {TAB_WELCOME, TAB_KITS, TAB_KITS, TAB_KITS, TAB_EXPLORE, TAB_EXPLORE};
	for (int i = 0; i < 6; i++)
		if (tabs[i] == a->tab && shown(a, pp[i]) && inside(pp[i]->r, x, y)) {
			pp[i]->top += d * 3;
			pp[i]->follow = pp[i] == &a->log && pp[i]->top >= pp[i]->nrows - visible(pp[i]);
			pane_clamp(pp[i]);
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

static void press(App *a, int x, int y)
{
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
		Button *bs[7] = {&a->b_build, &a->b_stop, &a->b_clear, &a->b_console, &a->b_vcomp, &a->b_vlog, &a->b_vboard};
		for (int i = 0; i < (draw_is_small() ? 7 : 3); i++)
			if (button_press(a, bs[i], x, y))
				return;
		if (a->pid == 0)
			for (int i = 0; i < 3; i++)
				if (inside(a->radio[i], x, y) && a->modes_ok[i] && a->mode != i) {
					a->mode = i;
					describe(a);
					return;
				}
		if (a->pid == 0)
			for (int i = 0; i < 2; i++)
				if (inside(a->vkradio[i], x, y))
					a->vkdev = i;
		Pane *ps[3] = {&a->list, &a->comp, &a->log};
		for (int i = 0; i < 3; i++)
			if (shown(a, ps[i]) && pane_press(a, ps[i], x, y))
				break;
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
	} else if (b == &a->b_console || b == &a->b_kit) {
		/* the list pops up with the choice in sight */
		Pane *p = b == &a->b_console ? &a->list : &a->kits;
		a->popup = p;
		p->top = p->sel - visible(p) / 2;
		pane_clamp(p);
	} else if (b == &a->b_vcomp || b == &a->b_vlog || b == &a->b_vboard) {
		a->view = b == &a->b_vlog ? 1 : b == &a->b_vboard ? 2 : 0;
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
		else if (a->tab == TAB_KITS && ks == K_RETURN)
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
		if (a->drag) {
			pane_drag(a, e->y);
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
		int r = plat_wait(p, fds, 2, anim ? 40 : -1, &ev, ready);
		if (r < 0)
			break;
		if (r > 0)
			dirty |= on_event(a, &ev);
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
	if (popup && draw_is_small() && tab != TAB_WELCOME) {
		/* the option menu pressed: the list it pops up */
		Button *b = tab == TAB_KITS ? &a->b_console : &a->b_kit;
		a->pressed = b;
		release(a, b->r.x, b->r.y);
	}
	if (logfile && draw_is_small() && a->view != 2)
		a->view = 1;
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
		"           [--log FILE] [--size WxH] [--vga] [--popup] [--board] [--src DIR]  the window drawn into a\n"
		"           PPM file, no display (--vga: as DOS's 320x200 screen shows it; --popup: its option menu's\n"
		"           list open; --board: the small UI's Board view)\n"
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
	int vga = 0, popup = 0, board = 0;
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
			tab = !strcmp(t, "kits") || !strcmp(t, "1") ? TAB_KITS
			    : !strcmp(t, "explore") || !strcmp(t, "2") ? TAB_EXPLORE : TAB_WELCOME;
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
		} else if (!strcmp(s, "--board")) {
			board = 1;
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
		BuildOpts o = {srcbuf, out, machine, mode, vk, self, jobs > 0 ? jobs : ncpu(), cfg, defs};
		return kit_build(&o);
	}
	App *a = calloc(1, sizeof *a);
	app_init(a, self, srcbuf, machine, mode);
	for (int i = 0; kitarg && i < a->nkits; i++)
		if (strstr(a->kitpaths[i], kitarg))
			explore_choose(a, i);
	if (board)
		a->view = 2;
	if (shotp)
		return shot(a, shotp, logp, w, h, tab, angle, translate, vga, popup);
	signal(SIGPIPE, SIG_IGN);
	return run_window(a);
}
