/* sdl3.h - the sdl3 resolute: the window the presenter shows frames in, and audio out.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * No description code calls SDL directly: the vulkan resolute's device
 * layer (tools/ctil/resolute/vulkan/present.c, built with LPS3_HAVE_SDL3)
 * opens the window, takes the instance extensions and the surface from
 * here, and polls the window's events (host-vkp-poll). The description
 * sees the window only as a mode of host-vkp-open.
 */
#ifndef CTIL_SDL3_H
#define CTIL_SDL3_H

#include <stdint.h>

/* Audio (built with LPS3_HAVE_SDL3, the unix resolute's mixer calls these):
 * the PS3's output as 48 kHz stereo signed 16-bit little-endian, to SDL's
 * default playback device. */
/* open the device stream -> 0, or -1 (no audio device: frames are dropped) */
int lps3_sdl3_audio_open(void);
/* queue N bytes of frames; dropped while more than MAX_MS are queued */
void lps3_sdl3_audio_push(const void *frames, uint32_t n, uint32_t max_ms);
void lps3_sdl3_audio_close(void);

#ifdef VK_VERSION_1_0
/* 1 when a display can be opened (a window makes sense) */
int lps3_sdl3_available(void);
/* open a window of WIDTH x HEIGHT -> 0, or -1 */
int lps3_sdl3_open(uint32_t width, uint32_t height);
/* the instance extensions a surface of the window needs */
const char *const *lps3_sdl3_instance_extensions(uint32_t *count);
/* the window's surface -> 0, or -1 */
int lps3_sdl3_surface(VkInstance instance, VkSurfaceKHR *surface);
/* handle the window's events -> 1 once it was asked to close */
int lps3_sdl3_poll(void);
void lps3_sdl3_close(void);
#endif

#endif
