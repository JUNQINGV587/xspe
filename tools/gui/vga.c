/* SPDX-License-Identifier: GPL-3.0-or-later
   vga.c: the GUI's MS-DOS back end (plat.h), for DJGPP's 32-bit programs under a DPMI host (CWSDPMI, HDPMI32):
   the VGA's mode 13h, 320x200 in 256 colours; the BIOS's own 8x8 font, read with int 10h AX=1130h BH=03h; the
   mouse through the int 33h driver; the keys through int 16h; the time from uclock() ([DOSVGA], docs/refs.md,
   all unverified). The picture (0xRRGGBB, draw.c) goes through draw.c's table of 32768 entries, 5 bits a
   channel (pal_lut), to its 256 colours (pal_vga), which the DAC is given at the start. Not built by `make`:
   `make dos` with DJGPP's cross compiler (README.md). */
#include "port.h"
#include "plat.h"

#include <dpmi.h>
#include <go32.h>
#include <pc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/movedata.h>
#include <time.h>

struct Plat {
	const unsigned char *lut; /* draw.c's pal_lut(): a 15-bit colour's palette index */
	unsigned char font[128 * 8];
	int mouse, buttons, mx, my, oldmode;
	unsigned char row[320];
};

static void bios_mode(int mode)
{
	__dpmi_regs r;
	memset(&r, 0, sizeof r);
	r.x.ax = (unsigned short)mode;
	__dpmi_int(0x10, &r);
}

static void mouse_show(Plat *p, int on)
{
	if (!p->mouse)
		return;
	__dpmi_regs r;
	memset(&r, 0, sizeof r);
	r.x.ax = on ? 1 : 2;
	__dpmi_int(0x33, &r);
}

Plat *plat_open(int *w, int *h, const char *title)
{
	(void)title;
	Plat *p = calloc(1, sizeof *p);
	if (!p || !(p->lut = pal_lut())) {
		free(p);
		fprintf(stderr, "gui: no memory\n");
		return NULL;
	}
	__dpmi_regs r;
	memset(&r, 0, sizeof r);
	r.h.ah = 0x0f; /* the mode now, to leave it as it was */
	__dpmi_int(0x10, &r);
	p->oldmode = r.h.al;
	bios_mode(0x13);
	/* the ROM's 8x8 font: ES:BP, the characters 0 to 127 */
	memset(&r, 0, sizeof r);
	r.x.ax = 0x1130;
	r.h.bh = 0x03;
	__dpmi_int(0x10, &r);
	dosmemget((unsigned long)r.x.es * 16 + r.x.bp, sizeof p->font, p->font);
	/* the palette: draw.c's 256 colours, 6 bits a channel in the DAC */
	const uint32_t *pal = pal_vga();
	outportb(0x3c8, 0);
	for (int i = 0; i < 256; i++) {
		outportb(0x3c9, (unsigned char)(pal[i] >> 18 & 0x3f));
		outportb(0x3c9, (unsigned char)(pal[i] >> 10 & 0x3f));
		outportb(0x3c9, (unsigned char)(pal[i] >> 2 & 0x3f));
	}
	memset(&r, 0, sizeof r);
	r.x.ax = 0; /* the mouse driver, reset: AX=FFFF when there is one */
	__dpmi_int(0x33, &r);
	p->mouse = r.x.ax == 0xffff;
	mouse_show(p, 1);
	*w = 320, *h = 200;
	return p;
}

void plat_present(Plat *p, const Canvas *c, Rect r)
{
	if (r.x < 0)
		r.w += r.x, r.x = 0;
	if (r.y < 0)
		r.h += r.y, r.y = 0;
	if (r.x + r.w > 320)
		r.w = 320 - r.x;
	if (r.y + r.h > 200)
		r.h = 200 - r.y;
	if (r.w <= 0 || r.h <= 0 || c->w < 320)
		return;
	mouse_show(p, 0);
	for (int y = r.y; y < r.y + r.h; y++) {
		const uint32_t *s = c->px + (size_t)y * (size_t)c->w + r.x;
		for (int i = 0; i < r.w; i++) {
			uint32_t v = s[i];
			p->row[i] = p->lut[PAL_CELL(v)];
		}
		dosmemput(p->row, (size_t)r.w, 0xa0000ul + (unsigned long)y * 320 + (unsigned long)r.x);
	}
	mouse_show(p, 1);
}

/* a key from int 16h, if one is waiting */
static int key_event(Ev *ev)
{
	__dpmi_regs r;
	memset(&r, 0, sizeof r);
	r.h.ah = 0x11;
	__dpmi_int(0x16, &r);
	if (r.x.flags & 0x40) /* ZF: none */
		return 0;
	memset(&r, 0, sizeof r);
	r.h.ah = 0x10;
	__dpmi_int(0x16, &r);
	int scan = r.h.ah, ch = r.h.al;
	memset(ev, 0, sizeof *ev);
	ev->type = EV_KEY;
	if (ch == 0 || ch == 0xe0) {
		switch (scan) {
		case 0x48: ev->key = K_UP; break;
		case 0x50: ev->key = K_DOWN; break;
		case 0x4b: ev->key = K_LEFT; break;
		case 0x4d: ev->key = K_RIGHT; break;
		case 0x47: ev->key = K_HOME; break;
		case 0x4f: ev->key = K_END; break;
		case 0x49: ev->key = K_PGUP; break;
		case 0x51: ev->key = K_PGDN; break;
		case 0x53: ev->key = K_DELETE; break;
		default: return 0;
		}
		return 1;
	}
	switch (ch) {
	case 8: ev->key = K_BACKSPACE; break;
	case 9: ev->key = K_TAB; break;
	case 13: ev->key = K_RETURN; break;
	case 27: ev->key = K_ESCAPE; break;
	}
	ev->text[0] = (char)ch, ev->ntext = 1;
	return 1;
}

/* the mouse's change since the last look: a press, a release or a motion */
static int mouse_event(Plat *p, Ev *ev)
{
	if (!p->mouse)
		return 0;
	__dpmi_regs r;
	memset(&r, 0, sizeof r);
	r.x.ax = 3;
	__dpmi_int(0x33, &r);
	int b = r.x.bx & 1, x = r.x.cx / 2, y = r.x.dx; /* mode 13h's x counts 0 to 639 */
	memset(ev, 0, sizeof *ev);
	ev->x = x, ev->y = y;
	if (b != p->buttons) {
		p->buttons = b, p->mx = x, p->my = y;
		ev->type = b ? EV_PRESS : EV_RELEASE;
		return 1;
	}
	if (x != p->mx || y != p->my) { /* a motion with or without the button: the tooltips want both */
		p->mx = x, p->my = y;
		ev->type = EV_MOTION;
		return 1;
	}
	return 0;
}

int plat_wait(Plat *p, const int *fds, int nfds, int timeout_ms, Ev *ev, int *ready)
{
	/* DOS runs no child beside the GUI: a descriptor is a finished command's output file (spawn.h), always
	   readable */
	int any = 0;
	for (int i = 0; i < nfds; i++)
		if (fds[i] >= 0)
			ready[i] = 1, any = 1;
	if (any)
		return 0;
	uclock_t end = uclock() + (uclock_t)timeout_ms * UCLOCKS_PER_SEC / 1000;
	for (;;) {
		if (key_event(ev) || mouse_event(p, ev))
			return 1;
		if (timeout_ms >= 0 && uclock() >= end)
			return 0;
		__dpmi_yield();
	}
}

int plat_fd(Plat *p) { return (void)p, -1; }
int plat_visible(Plat *p) { return (void)p, 1; }
const unsigned char *plat_font8(Plat *p) { return p->font; }
const uint32_t *plat_palette(Plat *p) { return (void)p, pal_vga(); }

void plat_close(Plat *p)
{
	mouse_show(p, 0);
	bios_mode(p->oldmode);
	free(p);
}
