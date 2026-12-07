/* SPDX-License-Identifier: GPL-3.0-or-later
   board.c: the Kit manager's picture of a machine: its board in simple shapes, with the parts mach.c read from the
   tree (mach.h's MachParts) placed roughly where such parts sit. The chip (the SoC, or the processors' package)
   holds the CPU and the other processors, the devices on the chip under them; the memories beside the chip; the
   controllers in the board's other room. Black outlines on white, no colour: the main CPU's outline doubled, a
   device this mode does not model dashed.

   Only the board's outline is the machine's own, not its parts: a table here, by machine. The Switch's is an L
   with notches and screw holes, as its mainboard is ([BOARDS], docs/refs.md, unverified); every other machine's a
   rectangle. The coordinates are thousandths of the picture's width and height. */
#include "port.h"
#include "board.h"

#include <string.h>

enum { INK = 0x000000, PAPER = 0xffffff };

typedef struct {
	int x0, y0, x1, y1;
} Zone;

typedef struct {
	const char *machine;
	int npts;
	int pts[2 * 16];
	int nholes;
	int holes[2 * 6];
	Zone chip, mem, ctrl[2];
	int nctrl;
} Shape;

static const Shape shapes[] = {
	/* the Switch: the board's long arm along the top, the short one down its left, a notch in each edge */
	{"nx", 10,
	 {0, 0, 1000, 0, 1000, 560, 640, 560, 640, 1000, 0, 1000, 0, 700, 30, 700, 30, 600, 0, 600},
	 4,
	 {40, 50, 960, 50, 960, 510, 40, 950},
	 {70, 60, 600, 520},
	 {650, 100, 930, 470},
	 {{80, 560, 600, 950}, {0, 0, 0, 0}},
	 1},
};

static const Shape rect = {NULL, 4, {0, 0, 1000, 0, 1000, 1000, 0, 1000}, 4, {40, 50, 960, 50, 960, 950, 40, 950},
			   {300, 120, 660, 620}, {700, 120, 950, 620}, {{50, 120, 260, 620}, {50, 680, 950, 930}}, 2};

static Rect zone(Rect r, Zone z)
{
	return (Rect){r.x + r.w * z.x0 / 1000, r.y + r.h * z.y0 / 1000, r.w * (z.x1 - z.x0) / 1000,
		      r.h * (z.y1 - z.y0) / 1000};
}

/* NAME in R, centred, cut to the letters that fit (none when fewer than 2 do) */
static void label(Canvas *c, Rect r, const char *name, uint32_t col)
{
	int fw = font_w(FONT_R), fh = font_h(FONT_R);
	int n = (int)strlen(name), room = (r.w - 2) / fw;
	if (n > room)
		n = room;
	if (n < 2 || r.h < fh)
		return;
	int tw = text_width(name, n, FONT_R);
	cv_text(c, r.x + (r.w - tw) / 2, r.y + (r.h - fh) / 2, name, n, FONT_R, col);
}

/* R's outline: solid, doubled (THICK) or dashed (not ON) */
static void outline(Canvas *c, Rect r, int thick, int on)
{
	if (on) {
		cv_rect(c, (Rect){r.x, r.y, r.w - 1, r.h - 1}, INK);
		if (thick)
			cv_rect(c, (Rect){r.x + 1, r.y + 1, r.w - 3, r.h - 3}, INK);
		return;
	}
	for (int i = 0; i < r.w; i += 4) {
		int n = i + 2 <= r.w ? 2 : r.w - i;
		cv_fill(c, r.x + i, r.y, n, 1, INK);
		cv_fill(c, r.x + i, r.y + r.h - 1, n, 1, INK);
	}
	for (int j = 0; j < r.h; j += 4) {
		int n = j + 2 <= r.h ? 2 : r.h - j;
		cv_fill(c, r.x, r.y + j, 1, n, INK);
		cv_fill(c, r.x + r.w - 1, r.y + j, 1, n, INK);
	}
}

/* a part: its outline and its name */
static void chip(Canvas *c, Rect r, const char *name, int thick, int on)
{
	if (r.w < 3 || r.h < 3)
		return;
	cv_fill(c, r.x, r.y, r.w, r.h, PAPER);
	outline(c, r, thick, on);
	label(c, r, name, INK);
}

/* N cells of a grid in R, as square as R allows; cell I */
static Rect cell(Rect r, int n, int i, int gap)
{
	/* cells half again as wide as high: room for a name */
	int cols = 1;
	while (cols * cols * r.h * 3 < n * r.w * 2 && cols < n)
		cols++;
	int rows = (n + cols - 1) / cols;
	/* a row too short for a letter takes fewer, wider cells */
	while (rows > 1 && r.h / rows < font_h(FONT_R) + 4 && cols < n)
		cols++, rows = (n + cols - 1) / cols;
	int cw = r.w / cols, ch = r.h / rows;
	return (Rect){r.x + (i % cols) * cw + gap / 2, r.y + (i / cols) * ch + gap / 2, cw - gap, ch - gap};
}

/* the parts drawn on the chip: the processors and the devices on it */
static int on_chip(const MachPart *q) { return q->kind == PART_CPU || q->kind == PART_COPRO || q->kind == PART_CHIP; }

static int count(const MachParts *p, int kind)
{
	int n = 0;
	for (int i = 0; i < p->n; i++)
		n += p->v[i].kind == kind;
	return n;
}

void board_draw(Canvas *c, Rect r, const MachParts *p, Rect *hit)
{
	if (hit && p)
		memset(hit, 0, (size_t)p->n * sizeof *hit);
	const Shape *s = &rect;
	for (size_t i = 0; i < sizeof shapes / sizeof *shapes; i++)
		if (p && !strcmp(p->machine, shapes[i].machine))
			s = &shapes[i];
	int small = draw_is_small(), gap = small ? 2 : 6;
	cv_fill(c, r.x, r.y, r.w, r.h, PAPER);
	Rect b = {r.x + gap, r.y + gap, r.w - 2 * gap, r.h - 2 * gap};
	int xy[2 * 16];
	for (int i = 0; i < s->npts; i++) {
		xy[2 * i] = b.x + b.w * s->pts[2 * i] / 1000;
		xy[2 * i + 1] = b.y + b.h * s->pts[2 * i + 1] / 1000;
	}
	cv_polyline(c, xy, s->npts, INK);
	int hr = small ? 2 : 4;
	for (int i = 0; i < s->nholes; i++)
		cv_circle(c, b.x + b.w * s->holes[2 * i] / 1000, b.y + b.h * s->holes[2 * i + 1] / 1000, hr, INK);
	if (!p || !p->n)
		return;

	/* the chip: its lid, its maker's name, and its floor plan by the parts' roles (mach.h, read from their files'
	   first lines): the memory controller on the side the memories are (the right in every shape), the display
	   blocks together along the bottom, the CPU cluster at the top left and the GPU beside it, the other blocks
	   under them. A role with no parts gives its room to the others */
	Rect z = zone(b, s->chip);
	outline(c, z, 1, 1);
	int fh = font_h(FONT_R), top = p->chip[0] ? fh + 2 : 0;
	if (p->chip[0])
		label(c, (Rect){z.x, z.y + 2, z.w, fh + 1}, p->chip, INK);
	Rect die = {z.x + gap, z.y + gap + top, z.w - 2 * gap, z.h - 2 * gap - top};
	int n[5] = {0}, cg = small ? 1 : 3;
	for (int i = 0; i < p->n; i++)
		if (on_chip(&p->v[i]))
			n[p->v[i].role]++;
	Rect g[5];
	Rect R = die;
	if (n[ROLE_MEMC]) {
		int w = R.w / 6, lw = text_width("MMMM", -1, FONT_R) + 6;
		if (w < lw)
			w = lw;
		g[ROLE_MEMC] = (Rect){R.x + R.w - w, R.y, w, R.h};
		R.w -= w + gap / 2;
	}
	if (n[ROLE_DISPLAY]) {
		int h = R.h / 4 > fh + 6 ? R.h / 4 : fh + 6;
		g[ROLE_DISPLAY] = (Rect){R.x, R.y + R.h - h, R.w, h};
		R.h -= h + gap / 2;
	}
	int ncg = n[ROLE_CPU] + n[ROLE_GPU];
	int th = !n[ROLE_IO] ? R.h : !ncg ? 0 : R.h * 11 / 20;
	if (n[ROLE_IO] && ncg && th < fh + 6)
		th = fh + 6;
	Rect T = {R.x, R.y, R.w, th};
	g[ROLE_IO] = (Rect){R.x, R.y + th + (th ? gap / 2 : 0), R.w, R.h - th - (th ? gap / 2 : 0)};
	int cw = !n[ROLE_GPU] ? T.w : !n[ROLE_CPU] ? 0 : T.w * n[ROLE_CPU] / ncg;
	if (n[ROLE_CPU] && n[ROLE_GPU]) {
		if (cw < T.w * 7 / 20)
			cw = T.w * 7 / 20;
		if (cw > T.w * 13 / 20)
			cw = T.w * 13 / 20;
	}
	g[ROLE_CPU] = (Rect){T.x, T.y, cw, T.h};
	g[ROLE_GPU] = (Rect){T.x + cw + (cw ? gap / 2 : 0), T.y, T.w - cw - (cw ? gap / 2 : 0), T.h};
	int k[5] = {0};
	for (int i = 0; i < p->n; i++) {
		const MachPart *q = &p->v[i];
		if (!on_chip(q))
			continue;
		Rect pr = cell(g[q->role], n[q->role], k[q->role]++, cg);
		chip(c, pr, q->name, q->kind == PART_CPU, q->on);
		if (hit)
			hit[i] = pr;
	}

	/* the memories beside the chip: the machine's own, else one with no name of its own */
	Rect m = zone(b, s->mem);
	int nmem = count(p, PART_MEM);
	if (!nmem)
		chip(c, cell(m, 2, 0, gap * 2), "RAM", 0, 1);
	for (int i = 0, j = 0; i < p->n; i++)
		if (p->v[i].kind == PART_MEM) {
			Rect mr = cell(m, nmem, j++, gap * 2);
			chip(c, mr, p->v[i].name, 0, p->v[i].on);
			if (hit)
				hit[i] = mr;
		}

	/* the controllers in the board's other room, the zones filled in turn, those of one role side by side */
	int nctl = count(p, PART_CTRL);
	if (!nctl)
		return;
	int per = (nctl + s->nctrl - 1) / s->nctrl;
	for (int r = 0, j = 0; r <= ROLE_IO; r++)
	for (int i = 0; i < p->n; i++) {
		if (p->v[i].kind != PART_CTRL || p->v[i].role != r)
			continue;
		int zi = j / per, in = j % per, here = zi == s->nctrl - 1 ? nctl - zi * per : per;
		Rect cr = cell(zone(b, s->ctrl[zi]), here, in, gap);
		chip(c, cr, p->v[i].name, 0, p->v[i].on);
		if (hit)
			hit[i] = cr;
		j++;
	}
}
