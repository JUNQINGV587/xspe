/* SPDX-License-Identifier: GPL-3.0-or-later
   draw.c: the GUI's pictures in memory (draw.h), with the bitmap fonts of font.h. */
#include "port.h"
#include "draw.h"
#include "font.h"

#include <stdio.h>
#include <string.h>

int font_w(int font) { return font == FONT_B ? FONT_BOLD_W : FONT_REGULAR_W; }
int font_h(int font) { return font == FONT_B ? FONT_BOLD_H : FONT_REGULAR_H; }

int text_width(const char *s, int n, int font)
{
	if (n < 0)
		n = (int)strlen(s);
	return n * font_w(font);
}

void cv_clip(Canvas *c, Rect r)
{
	int x0 = r.x < 0 ? 0 : r.x, y0 = r.y < 0 ? 0 : r.y;
	int x1 = r.x + r.w > c->w ? c->w : r.x + r.w, y1 = r.y + r.h > c->h ? c->h : r.y + r.h;
	c->clip = (Rect){x0, y0, x1 > x0 ? x1 - x0 : 0, y1 > y0 ? y1 - y0 : 0};
}

void cv_noclip(Canvas *c) { c->clip = (Rect){0, 0, c->w, c->h}; }

static void dot(Canvas *c, int x, int y, uint32_t col)
{
	if (x >= c->clip.x && y >= c->clip.y && x < c->clip.x + c->clip.w && y < c->clip.y + c->clip.h)
		c->px[(size_t)y * (size_t)c->w + (size_t)x] = col;
}

void cv_fill(Canvas *c, int x, int y, int w, int h, uint32_t col)
{
	int x0 = x < c->clip.x ? c->clip.x : x, y0 = y < c->clip.y ? c->clip.y : y;
	int x1 = x + w, y1 = y + h;
	if (x1 > c->clip.x + c->clip.w)
		x1 = c->clip.x + c->clip.w;
	if (y1 > c->clip.y + c->clip.h)
		y1 = c->clip.y + c->clip.h;
	for (int j = y0; j < y1; j++) {
		uint32_t *row = c->px + (size_t)j * (size_t)c->w;
		for (int i = x0; i < x1; i++)
			row[i] = col;
	}
}

void cv_rect(Canvas *c, Rect r, uint32_t col)
{
	cv_fill(c, r.x, r.y, r.w, 1, col);
	cv_fill(c, r.x, r.y + r.h - 1, r.w, 1, col);
	cv_fill(c, r.x, r.y, 1, r.h, col);
	cv_fill(c, r.x + r.w - 1, r.y, 1, r.h, col);
}

void cv_shadow(Canvas *c, Rect r, int t, int raised)
{
	uint32_t a = raised ? C_TOP : C_BOTTOM, b = raised ? C_BOTTOM : C_TOP;
	for (int i = 0; i < t; i++) {
		int x = r.x + i, y = r.y + i, w = r.w - 2 * i, h = r.h - 2 * i;
		if (w <= 0 || h <= 0)
			break;
		cv_fill(c, x, y, w - 1, 1, a);
		cv_fill(c, x, y, 1, h - 1, a);
		cv_fill(c, x + 1, y + h - 1, w - 1, 1, b);
		cv_fill(c, x + w - 1, y + 1, 1, h - 1, b);
	}
}

void cv_frame(Canvas *c, Rect r, const char *title)
{
	int ty = r.y + font_h(FONT_B) / 2;
	Rect in = {r.x, ty, r.w, r.h - (ty - r.y)};
	/* etched in: a dark line with a light one inside it, offset by a dot */
	cv_rect(c, (Rect){in.x, in.y, in.w - 1, in.h - 1}, C_BOTTOM);
	cv_rect(c, (Rect){in.x + 1, in.y + 1, in.w - 1, in.h - 1}, C_TOP);
	if (title && *title) {
		int tw = text_width(title, -1, FONT_B);
		cv_fill(c, r.x + 8, ty - 1, tw + 6, 3, C_BG);
		cv_text(c, r.x + 11, r.y, title, -1, FONT_B, C_TEXT);
	}
}

int cv_text(Canvas *c, int x, int y, const char *s, int n, int font, uint32_t col)
{
	if (n < 0)
		n = (int)strlen(s);
	int w = font_w(font), h = font_h(font);
	for (int k = 0; k < n; k++) {
		unsigned char ch = (unsigned char)s[k];
		if (ch == '\t')
			ch = ' ';
		if (ch < 32 || ch > 126)
			ch = '?';
		const unsigned char *g = font == FONT_B ? font_bold[ch - 32] : font_regular[ch - 32];
		int gx = x + k * w;
		if (gx >= c->clip.x + c->clip.w)
			break;
		if (gx + w <= c->clip.x)
			continue;
		for (int j = 0; j < h; j++)
			for (int i = 0; i < w; i++)
				if (g[j] & 0x80 >> i)
					dot(c, gx + i, y + j, col);
	}
	return n * w;
}

void cv_diamond(Canvas *c, int cx, int cy, int size, int set, int enabled)
{
	int r = size / 2;
	/* the inside, then the shadows: the upper half's edges light when out, dark when in */
	for (int j = -r; j <= r; j++) {
		int span = r - (j < 0 ? -j : j);
		for (int i = -span; i <= span; i++)
			dot(c, cx + i, cy + j, set ? (enabled ? C_RADIO : C_TROUGH) : C_BG);
	}
	uint32_t up = set ? C_BOTTOM : C_TOP, down = set ? C_TOP : C_BOTTOM;
	for (int t = 0; t < 2; t++)
		for (int j = -(r - t); j <= r - t; j++) {
			int span = r - t - (j < 0 ? -j : j);
			dot(c, cx - span, cy + j, j <= 0 ? up : down);
			dot(c, cx + span, cy + j, j < 0 ? up : down);
		}
}

void cv_arrow(Canvas *c, Rect r, int dir, int pressed)
{
	cv_fill(c, r.x, r.y, r.w, r.h, C_BG);
	int cx = r.x + r.w / 2, cy = r.y + r.h / 2, s = (r.w < r.h ? r.w : r.h) / 2 - 2;
	uint32_t lit = pressed ? C_BOTTOM : C_TOP, dark = pressed ? C_TOP : C_BOTTOM;
	for (int k = 0; k <= s; k++) {
		/* row k from the tip, each a span of 2k+1 dots */
		for (int i = -k; i <= k; i++) {
			int x, y;
			switch (dir) {
			case 0: x = cx + i, y = cy - s / 2 + k; break;
			case 1: x = cx + i, y = cy + s / 2 - k; break;
			case 2: x = cx - s / 2 + k, y = cy + i; break;
			default: x = cx + s / 2 - k, y = cy + i; break;
			}
			uint32_t col = C_BG;
			if (i == -k || (k == s && dir == 1) || (k == s && dir == 3))
				col = dir == 1 || dir == 3 ? (i == -k ? lit : dark) : lit;
			if (i == k || (k == s && (dir == 0 || dir == 2)))
				col = dir == 0 || dir == 2 ? (i == k ? dark : dark) : (i == k ? dark : col);
			dot(c, x, y, col);
		}
	}
}

int cv_write_ppm(const Canvas *c, const char *path)
{
	FILE *f = fopen(path, "wb");
	if (!f)
		return -1;
	fprintf(f, "P6\n%d %d\n255\n", c->w, c->h);
	for (int i = 0; i < c->w * c->h; i++) {
		unsigned char p[3] = {(unsigned char)(c->px[i] >> 16), (unsigned char)(c->px[i] >> 8),
				      (unsigned char)c->px[i]};
		fwrite(p, 1, 3, f);
	}
	return fclose(f);
}
