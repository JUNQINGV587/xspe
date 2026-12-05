/* sdlicon.c - the window's icon as the binary carries it (sdl3.c, CTIL_SDL3_ICON): dist/mascot.svg drawn at
 * build time (cmake/icon.cmake), decoded by SDL from the PNG bytes. Prints its size, a corner (transparent), a
 * pixel of the mascot's eye (white, opaque) and whether the mascot covers over 10000 opaque pixels.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdio.h>

#include <SDL3/SDL.h>

#include "sdl3.h"

int main(void)
{
	SDL_Surface *icon = CTIL_N(sdl3_icon)();
	SDL_Surface *rgba;
	Uint8 r, g, b, a, ca;
	int x, y, opaque = 0;
	if (!icon) {
		printf("no icon: %s\n", SDL_GetError());
		return 1;
	}
	rgba = SDL_ConvertSurface(icon, SDL_PIXELFORMAT_RGBA32);
	if (!rgba) {
		printf("no RGBA copy: %s\n", SDL_GetError());
		return 1;
	}
	for (y = 0; y < rgba->h; y++)
		for (x = 0; x < rgba->w; x++)
			if (SDL_ReadSurfacePixel(rgba, x, y, &r, &g, &b, &a) && a == 255)
				opaque++;
	SDL_ReadSurfacePixel(rgba, 0, 0, &r, &g, &b, &ca);
	SDL_ReadSurfacePixel(rgba, 178, 124, &r, &g, &b, &a);
	printf("icon %dx%d, corner alpha %d, eye %d %d %d %d, over 10000 opaque: %s\n", rgba->w, rgba->h, ca, r, g, b,
	       a, opaque > 10000 ? "yes" : "no");
	SDL_DestroySurface(rgba);
	SDL_DestroySurface(icon);
	return 0;
}
