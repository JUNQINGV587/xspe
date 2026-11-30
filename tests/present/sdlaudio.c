/* sdlaudio.c - the sdl3 resolute's audio out on SDL's dummy driver: frames
 * are queued, and dropped beyond the cap.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdio.h>
#include <stdlib.h>
#include <SDL3/SDL.h>
#include "sdl3.h"

int main(void)
{
	static short frames[256 * 2];
	int i;
	SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "dummy");
	if (CTIL_N(sdl3_audio_open)() != 0) {
		puts("audio open failed");
		return 1;
	}
	for (i = 0; i < 256; i++)
		frames[2 * i] = frames[2 * i + 1] = (short)(i * 64);
	/* 100 periods of 5.33 ms = 533 ms offered, at most ~200 ms (+1 period) kept */
	for (i = 0; i < 100; i++)
		CTIL_N(sdl3_audio_push)(frames, sizeof frames, 200);
	puts("audio ok");
	CTIL_N(sdl3_audio_close)();
	SDL_Quit();
	return 0;
}
