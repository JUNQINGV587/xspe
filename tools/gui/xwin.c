/* SPDX-License-Identifier: GPL-3.0-or-later
   xwin.c: the GUI's X11 back end (plat.h): a window of plain Xlib, the picture sent with XPutImage, the events
   read into plat.h's. */
#include "port.h"
#include "plat.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/time.h>

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>

struct Plat {
	Display *dpy;
	Window win;
	GC gc;
	Visual *vis;
	int depth, w, h, mapped;
	XImage *img;
	Atom wm_delete;
};

static int shift_of(unsigned long mask)
{
	int s = 0;
	while (mask && !(mask & 1))
		mask >>= 1, s++;
	return s;
}

static int bits_of(unsigned long mask)
{
	int b = 0;
	for (; mask; mask >>= 1)
		b += (int)(mask & 1);
	return b;
}

static int image(Plat *p, int w, int h)
{
	if (p->img)
		XDestroyImage(p->img); /* frees its data */
	int bpp = p->depth > 16 ? 32 : 16;
	char *data = malloc((size_t)w * (size_t)h * (size_t)(bpp / 8));
	if (!data)
		return -1;
	p->img = XCreateImage(p->dpy, p->vis, (unsigned)p->depth, ZPixmap, 0, data, (unsigned)w, (unsigned)h, bpp, 0);
	p->w = w, p->h = h;
	return p->img ? 0 : -1;
}

Plat *plat_open(int *w, int *h, const char *title)
{
	Plat *p = calloc(1, sizeof *p);
	if (!p)
		return NULL;
	p->dpy = XOpenDisplay(NULL);
	if (!p->dpy) {
		const char *d = getenv("DISPLAY");
		fprintf(stderr,
			"gui: no X display (DISPLAY=%s). Without one: gui --build MACHINE [MODE] [--src DIR] "
			"(gui --help says more)\n",
			d ? d : "");
		free(p);
		return NULL;
	}
	int scr = DefaultScreen(p->dpy);
	p->vis = DefaultVisual(p->dpy, scr);
	p->depth = DefaultDepth(p->dpy, scr);
	if (p->vis->class != TrueColor || p->depth < 15) {
		fprintf(stderr, "gui: the display's default visual is not TrueColor of 15 bits or more\n");
		XCloseDisplay(p->dpy);
		free(p);
		return NULL;
	}
	p->win = XCreateSimpleWindow(p->dpy, RootWindow(p->dpy, scr), 0, 0, (unsigned)*w, (unsigned)*h, 0, 0, C_BG);
	XStoreName(p->dpy, p->win, title);
	XClassHint ch = {"xspe-gui", "XspeGui"};
	XSetClassHint(p->dpy, p->win, &ch);
	XSizeHints sh = {0};
	sh.flags = PMinSize;
	sh.min_width = 320, sh.min_height = 200; /* below 760x520 the small UI (gui.c) */
	XSetWMNormalHints(p->dpy, p->win, &sh);
	p->wm_delete = XInternAtom(p->dpy, "WM_DELETE_WINDOW", False);
	XSetWMProtocols(p->dpy, p->win, &p->wm_delete, 1);
	XSelectInput(p->dpy, p->win,
		     ExposureMask | ButtonPressMask | ButtonReleaseMask | PointerMotionMask | KeyPressMask |
			     StructureNotifyMask);
	p->gc = XCreateGC(p->dpy, p->win, 0, NULL);
	if (image(p, *w, *h)) {
		plat_close(p);
		return NULL;
	}
	XMapWindow(p->dpy, p->win);
	return p;
}

void plat_present(Plat *p, const Canvas *c, Rect r)
{
	if (c->w != p->w || c->h != p->h)
		if (image(p, c->w, c->h))
			return;
	XImage *im = p->img;
	unsigned long rm = im->red_mask, gm = im->green_mask, bm = im->blue_mask;
	int direct = im->bits_per_pixel == 32 && rm == 0xff0000 && gm == 0xff00 && bm == 0xff &&
		     im->byte_order == (*(const unsigned char *)&(uint32_t){1} ? LSBFirst : MSBFirst);
	int rs = shift_of(rm), gs = shift_of(gm), bs = shift_of(bm);
	int rb = bits_of(rm), gb = bits_of(gm), bb = bits_of(bm);
	for (int y = r.y; y < r.y + r.h; y++) {
		const uint32_t *src = c->px + (size_t)y * (size_t)c->w;
		if (direct) {
			memcpy(im->data + (size_t)y * (size_t)im->bytes_per_line + (size_t)r.x * 4, src + r.x,
			       (size_t)r.w * 4);
			continue;
		}
		for (int i = r.x; i < r.x + r.w; i++) {
			uint32_t v = src[i];
			unsigned long px = ((unsigned long)(v >> 16 & 0xff) >> (8 - rb) << rs) |
					   ((unsigned long)(v >> 8 & 0xff) >> (8 - gb) << gs) |
					   ((unsigned long)(v & 0xff) >> (8 - bb) << bs);
			XPutPixel(im, i, y, px);
		}
	}
	XPutImage(p->dpy, p->win, p->gc, im, r.x, r.y, r.x, r.y, (unsigned)r.w, (unsigned)r.h);
	XFlush(p->dpy);
}

static int key_of(KeySym ks)
{
	switch (ks) {
	case XK_Left: return K_LEFT;
	case XK_Right: return K_RIGHT;
	case XK_Up: return K_UP;
	case XK_Down: return K_DOWN;
	case XK_Home: return K_HOME;
	case XK_End: return K_END;
	case XK_Prior: return K_PGUP;
	case XK_Next: return K_PGDN;
	case XK_BackSpace: return K_BACKSPACE;
	case XK_Delete: return K_DELETE;
	case XK_Return:
	case XK_KP_Enter: return K_RETURN;
	case XK_Tab: return K_TAB;
	case XK_Escape: return K_ESCAPE;
	}
	return K_NONE;
}

/* the next queued X event as plat.h's: 1, or 0 when it was one the GUI does not want */
static int next_event(Plat *p, Ev *ev)
{
	XEvent e;
	XNextEvent(p->dpy, &e);
	memset(ev, 0, sizeof *ev);
	switch (e.type) {
	case Expose: ev->type = EV_EXPOSE; return 1;
	case MapNotify: p->mapped = 1; ev->type = EV_EXPOSE; return 1;
	case UnmapNotify: p->mapped = 0; return 0;
	case ConfigureNotify:
		ev->type = EV_RESIZE, ev->w = e.xconfigure.width, ev->h = e.xconfigure.height;
		return 1;
	case ButtonPress:
		ev->x = e.xbutton.x, ev->y = e.xbutton.y;
		if (e.xbutton.button == Button1)
			ev->type = EV_PRESS;
		else if (e.xbutton.button == Button4 || e.xbutton.button == Button5)
			ev->type = EV_WHEEL, ev->dir = e.xbutton.button == Button4 ? -1 : 1;
		else
			return 0;
		return 1;
	case ButtonRelease:
		if (e.xbutton.button != Button1)
			return 0;
		ev->type = EV_RELEASE, ev->x = e.xbutton.x, ev->y = e.xbutton.y;
		return 1;
	case MotionNotify:
		/* only the last of a run of motions */
		while (XCheckTypedWindowEvent(p->dpy, p->win, MotionNotify, &e))
			;
		ev->type = EV_MOTION, ev->x = e.xmotion.x, ev->y = e.xmotion.y;
		return 1;
	case KeyPress: {
		KeySym ks;
		int n = XLookupString(&e.xkey, ev->text, (int)sizeof ev->text - 1, &ks, NULL);
		ev->type = EV_KEY, ev->key = key_of(ks), ev->ntext = n > 0 ? n : 0;
		return 1;
	}
	case ClientMessage:
		if ((Atom)e.xclient.data.l[0] != p->wm_delete)
			return 0;
		ev->type = EV_QUIT;
		return 1;
	}
	return 0;
}

int plat_wait(Plat *p, const int *fds, int nfds, int timeout_ms, Ev *ev, int *ready)
{
	for (;;) {
		while (XPending(p->dpy))
			if (next_event(p, ev))
				return 1;
		int xfd = ConnectionNumber(p->dpy), nfd = xfd;
		fd_set rd;
		FD_ZERO(&rd);
		FD_SET(xfd, &rd);
		for (int i = 0; i < nfds; i++)
			if (fds[i] >= 0) {
				FD_SET(fds[i], &rd);
				if (fds[i] > nfd)
					nfd = fds[i];
			}
		struct timeval tv = {timeout_ms / 1000, timeout_ms % 1000 * 1000};
		int r = select(nfd + 1, &rd, NULL, NULL, timeout_ms < 0 ? NULL : &tv);
		if (r < 0)
			return errno == EINTR ? 0 : -1;
		if (r == 0)
			return 0;
		int any = 0;
		for (int i = 0; i < nfds; i++)
			if (fds[i] >= 0 && FD_ISSET(fds[i], &rd))
				ready[i] = 1, any = 1;
		if (any)
			return 0;
		/* the display's alone: read it, and wait again if it brought no event the GUI wants */
		if (!XPending(p->dpy) && timeout_ms == 0)
			return 0;
	}
}

int plat_fd(Plat *p) { return ConnectionNumber(p->dpy); }
int plat_visible(Plat *p) { return p->mapped; }
const unsigned char *plat_font8(Plat *p) { return (void)p, NULL; }
const uint32_t *plat_palette(Plat *p) { return (void)p, NULL; }

void plat_close(Plat *p)
{
	if (p->img)
		XDestroyImage(p->img);
	if (p->gc)
		XFreeGC(p->dpy, p->gc);
	XCloseDisplay(p->dpy);
	free(p);
}
