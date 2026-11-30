/* sdl3.c - the sdl3 resolute on SDL 3.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdint.h>
#include <stdlib.h>

#include <vulkan/vulkan.h>
#include <SDL3/SDL.h>
#include <SDL3/SDL_vulkan.h>

#include "sdl3.h"

static SDL_Window *window;
static int quit;

int CTIL_N(sdl3_available)(void)
{
	return getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL;
}

int CTIL_N(sdl3_open)(uint32_t width, uint32_t height)
{
	if (!SDL_Init(SDL_INIT_VIDEO)) {
		SDL_Log(CTIL_NAME ": SDL_Init: %s", SDL_GetError());
		return -1;
	}
	window = SDL_CreateWindow(CTIL_NAME, (int)width, (int)height, SDL_WINDOW_VULKAN | SDL_WINDOW_RESIZABLE);
	if (!window) {
		SDL_Log(CTIL_NAME ": SDL_CreateWindow: %s", SDL_GetError());
		return -1;
	}
	quit = 0;
	return 0;
}

const char *const *CTIL_N(sdl3_instance_extensions)(uint32_t *count)
{
	Uint32 n = 0;
	const char *const *e = SDL_Vulkan_GetInstanceExtensions(&n);
	*count = n;
	return e;
}

int CTIL_N(sdl3_surface)(VkInstance instance, VkSurfaceKHR *surface)
{
	if (!SDL_Vulkan_CreateSurface(window, instance, NULL, surface)) {
		SDL_Log(CTIL_NAME ": SDL_Vulkan_CreateSurface: %s", SDL_GetError());
		return -1;
	}
	return 0;
}

int CTIL_N(sdl3_poll)(void)
{
	SDL_Event e;
	while (SDL_PollEvent(&e))
		if (e.type == SDL_EVENT_QUIT || e.type == SDL_EVENT_WINDOW_CLOSE_REQUESTED)
			quit = 1;
	return quit;
}

void CTIL_N(sdl3_close)(void)
{
	if (window)
		SDL_DestroyWindow(window);
	window = NULL;
	SDL_Quit();
}

/* ---- audio ---- */

static SDL_AudioStream *audio;

int CTIL_N(sdl3_audio_open)(void)
{
	SDL_AudioSpec spec;
	if (audio)
		return 0;
	if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) {
		SDL_Log(CTIL_NAME ": SDL audio: %s", SDL_GetError());
		return -1;
	}
	spec.format = SDL_AUDIO_S16LE;
	spec.channels = 2;
	spec.freq = 48000;
	audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
	if (!audio) {
		SDL_Log(CTIL_NAME ": SDL_OpenAudioDeviceStream: %s", SDL_GetError());
		return -1;
	}
	SDL_ResumeAudioStreamDevice(audio);
	return 0;
}

void CTIL_N(sdl3_audio_push)(const void *frames, uint32_t n, uint32_t max_ms)
{
	/* 48000 frames of 4 bytes a second */
	if (!audio || SDL_GetAudioStreamQueued(audio) > (int)(max_ms * 192))
		return;
	SDL_PutAudioStreamData(audio, frames, (int)n);
}

void CTIL_N(sdl3_audio_close)(void)
{
	if (audio) {
		SDL_DestroyAudioStream(audio);
		audio = NULL;
		SDL_QuitSubSystem(SDL_INIT_AUDIO);
	}
}
