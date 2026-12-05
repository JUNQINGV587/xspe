/* screen.c - the screen resolute: a picture in memory, in a window or offscreen (screen.h).
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "screen.h"
#ifdef CTIL_HAVE_SDL3
#include "sdl3.h"
#endif

static struct {
	int open, window;
	uint32_t *next, *shown;     /* the picture being put, the last one shown */
	uint32_t cap, width, height;
	uint32_t frames;
} S;

int32_t CTIL_N(host_scr_open)(uint32_t width, uint32_t height, uint32_t mode)
{
	if (S.open)
		return 0;
	memset(&S, 0, sizeof S);
#ifdef CTIL_HAVE_SDL3
	if (mode == 1 || (mode == 0 && CTIL_N(sdl3_available)())) {
		if (CTIL_N(sdl3_open_picture)(width, height))
			return -2;
		S.window = 1;
		if (getenv(CTIL_ENV("PRESENT_DUMP")))
			fprintf(stderr, "present: --dump-frames (" CTIL_ENV("PRESENT_DUMP") "=%s) writes the frames of a headless "
				"run, and this one shows them in a window: none is written (give --headless)\n",
				getenv(CTIL_ENV("PRESENT_DUMP")));
	}
#else
	(void)width;
	(void)height;
	if (mode == 1) {
		fprintf(stderr, "present: no window (built without SDL3)\n");
		return -2;
	}
	if (mode == 0 && (getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL))
		return -5;
#endif
	S.open = 1;
	return 0;
}

void CTIL_N(host_scr_put)(uint32_t i, uint32_t rgba)
{
	if (i >= S.cap) {
		uint32_t cap = S.cap ? S.cap : 65536;
		uint32_t *n, *s;
		while (cap <= i)
			cap *= 2;
		n = realloc(S.next, (size_t)cap * 4);
		s = realloc(S.shown, (size_t)cap * 4);
		if (n)
			S.next = n;
		if (s)
			S.shown = s;
		if (!n || !s)
			return;
		S.cap = cap;
	}
	S.next[i] = rgba;
}

static int write_ppm(const char *path)
{
	FILE *f;
	uint32_t i, n = S.width * S.height;
	if (!S.shown || n == 0)
		return -1;
	f = fopen(path, "wb");
	if (!f)
		return -1;
	fprintf(f, "P6\n%u %u\n255\n", S.width, S.height);
	for (i = 0; i < n; i++) {
		uint32_t c = S.shown[i];
		putc((int)(c & 0xFF), f);
		putc((int)((c >> 8) & 0xFF), f);
		putc((int)((c >> 16) & 0xFF), f);
	}
	fclose(f);
	return 0;
}

int32_t CTIL_N(host_scr_show)(uint32_t width, uint32_t height)
{
	uint32_t n = width * height;
	if (!S.open || n == 0 || n > S.cap)
		return -1;
	memcpy(S.shown, S.next, (size_t)n * 4);
	S.width = width;
	S.height = height;
	S.frames++;
#ifdef CTIL_HAVE_SDL3
	if (S.window)
		return CTIL_N(sdl3_show_picture)(S.shown, width, height);
#endif
	{
		const char *dir = getenv(CTIL_ENV("PRESENT_DUMP"));
		if (dir) {
			char path[1024];
			snprintf(path, sizeof path, "%s/frame-%05u.ppm", dir, S.frames);
			write_ppm(path);
		}
	}
	return 0;
}

int32_t CTIL_N(host_scr_poll)(void)
{
#ifdef CTIL_HAVE_SDL3
	if (S.window)
		return CTIL_N(sdl3_poll)();
#endif
	return 0;
}

int32_t CTIL_N(host_scr_dump)(const char *path)
{
	return write_ppm(path);
}

void CTIL_N(host_scr_close)(void)
{
#ifdef CTIL_HAVE_SDL3
	if (S.window)
		CTIL_N(sdl3_close)();
#endif
	free(S.next);
	free(S.shown);
	memset(&S, 0, sizeof S);
}
