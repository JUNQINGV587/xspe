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

int lps3_sdl3_available(void)
{
	return getenv("DISPLAY") != NULL || getenv("WAYLAND_DISPLAY") != NULL;
}

int lps3_sdl3_open(uint32_t width, uint32_t height)
{
	if (!SDL_Init(SDL_INIT_VIDEO)) {
		SDL_Log("lisp-ps3: SDL_Init: %s", SDL_GetError());
		return -1;
	}
	window = SDL_CreateWindow("lisp-ps3", (int)width, (int)height, SDL_WINDOW_VULKAN | SDL_WINDOW_RESIZABLE);
	if (!window) {
		SDL_Log("lisp-ps3: SDL_CreateWindow: %s", SDL_GetError());
		return -1;
	}
	quit = 0;
	return 0;
}

const char *const *lps3_sdl3_instance_extensions(uint32_t *count)
{
	Uint32 n = 0;
	const char *const *e = SDL_Vulkan_GetInstanceExtensions(&n);
	*count = n;
	return e;
}

int lps3_sdl3_surface(VkInstance instance, VkSurfaceKHR *surface)
{
	if (!SDL_Vulkan_CreateSurface(window, instance, NULL, surface)) {
		SDL_Log("lisp-ps3: SDL_Vulkan_CreateSurface: %s", SDL_GetError());
		return -1;
	}
	return 0;
}

int lps3_sdl3_poll(void)
{
	SDL_Event e;
	while (SDL_PollEvent(&e))
		if (e.type == SDL_EVENT_QUIT || e.type == SDL_EVENT_WINDOW_CLOSE_REQUESTED)
			quit = 1;
	return quit;
}

void lps3_sdl3_close(void)
{
	if (window)
		SDL_DestroyWindow(window);
	window = NULL;
	SDL_Quit();
}
