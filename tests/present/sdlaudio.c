/* sdlaudio.c - the sdl3 resolute's audio out on SDL's dummy driver: by
 * default a queue held by its cap alone; adaptive ($KIT_AUDIO_QUEUE), the
 * queue's cushion (the device starts with the first block, an underrun
 * raises its target), the stream's frequency ratio that brings the queue to
 * the target, and the blocks dropped beyond the cap.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdio.h>
#include <stdlib.h>
#include <SDL3/SDL.h>
#include "sdl3.h"

static int bad;

static void want(const char *what, float got, float value)
{
	if (got - value > 0.0005f || value - got > 0.0005f) {
		printf("%s: %.4f, not %.4f\n", what, (double)got, (double)value);
		bad = 1;
	}
}

int main(void)
{
	static short frames[256 * 2];
	int i;
	SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "dummy");
	for (i = 0; i < 256; i++)
		frames[2 * i] = frames[2 * i + 1] = (short)(i * 64);
	/* the default: 2.1 s offered at once keep the stream at its own rate (the cap drops the rest) */
	if (CTIL_N(sdl3_audio_open)(0) != 0) {
		puts("audio open failed");
		return 1;
	}
	for (i = 0; i < 400; i++)
		CTIL_N(sdl3_audio_push)(frames, sizeof frames, 200);
	want("ratio with about 200 ms queued, not adaptive", CTIL_N(sdl3_audio_rate)(), 1.0f);
	CTIL_N(sdl3_audio_close)();
	if (CTIL_N(sdl3_audio_open)(1) != 0) {
		puts("audio open (adaptive) failed");
		return 1;
	}
	/* the ratio: 1 within a quarter of the target, then 0.0005 a millisecond, 0.97 to 1.05 */
	want("ratio at 40 ms, target 40", CTIL_N(sdl3_audio_ratio)(40.0f, 40.0f), 1.0f);
	want("ratio at 30 ms, target 40", CTIL_N(sdl3_audio_ratio)(30.0f, 40.0f), 1.0f);
	want("ratio at 50 ms, target 40", CTIL_N(sdl3_audio_ratio)(50.0f, 40.0f), 1.0f);
	want("ratio at 90 ms, target 40", CTIL_N(sdl3_audio_ratio)(90.0f, 40.0f), 1.02f);
	want("ratio at 180 ms, target 40", CTIL_N(sdl3_audio_ratio)(180.0f, 40.0f), 1.05f);
	want("ratio at 20 ms, target 40", CTIL_N(sdl3_audio_ratio)(20.0f, 40.0f), 0.995f);
	want("ratio at 0 ms, target 40", CTIL_N(sdl3_audio_ratio)(0.0f, 40.0f), 0.985f);
	want("ratio at 200 ms, target 160", CTIL_N(sdl3_audio_ratio)(200.0f, 160.0f), 1.0f);
	want("ratio at 120 ms, target 160", CTIL_N(sdl3_audio_ratio)(120.0f, 160.0f), 1.0f);
	want("ratio at 250 ms, target 160", CTIL_N(sdl3_audio_ratio)(250.0f, 160.0f), 1.025f);
	want("ratio at 0 ms, target 160", CTIL_N(sdl3_audio_ratio)(0.0f, 160.0f), 0.97f);
	/* the target: up by what an underrun missed and 10 ms, 160 at most; down 2 ms a second (187.5 blocks) */
	want("target 40 after 20 ms missed", CTIL_N(sdl3_audio_cushion)(40.0f, 20.0f), 70.0f);
	want("target 150 after 20 ms missed", CTIL_N(sdl3_audio_cushion)(150.0f, 20.0f), 160.0f);
	want("target 70 after a block with nothing missed", CTIL_N(sdl3_audio_cushion)(70.0f, 0.0f), 70.0f - 2.0f / 187.5f);
	want("target 40 after a block with nothing missed", CTIL_N(sdl3_audio_cushion)(40.0f, 0.0f), 40.0f);
	/* no block for 150 ms after the open: the device has not started, so the first block finds nothing missed */
	SDL_Delay(150);
	CTIL_N(sdl3_audio_push)(frames, sizeof frames, 200);
	want("target at the first block", CTIL_N(sdl3_audio_target)(), 40.0f);
	want("ratio at the first block", CTIL_N(sdl3_audio_rate)(), 1.0f);
	/* 400 periods of 5.33 ms = 2.1 s offered at once: about 200 ms (+1 period) kept, the rest dropped; the
	   device starts, and with that much queued the stream plays at its fastest */
	for (i = 0; i < 400; i++)
		CTIL_N(sdl3_audio_push)(frames, sizeof frames, 200);
	want("ratio with about 200 ms queued, target 40", CTIL_N(sdl3_audio_rate)(), 1.05f);
	/* 600 ms with no block: the device empties the queue and then finds it short; the next block raises the target */
	SDL_Delay(600);
	CTIL_N(sdl3_audio_push)(frames, sizeof frames, 200);
	want("target after the device ran dry for over 120 ms", CTIL_N(sdl3_audio_target)(), 160.0f);
	if (bad)
		return 1;
	puts("audio ok");
	CTIL_N(sdl3_audio_close)();
	SDL_Quit();
	return 0;
}
