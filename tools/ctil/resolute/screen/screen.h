/* screen.h - the screen resolute: a picture in memory shown on the platform (screen.c).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * src/present/vdhosts.lisp's defhosts: the output of a build whose GPU host has no window of its
 * own (XSPE_GPU=voodoo with no card: the reference Voodoo's front buffer read through its LFB).
 * A window (built with CTIL_HAVE_SDL3: the sdl3 resolute's sdl3_open_picture) or offscreen: the
 * last picture kept for a shot, and each one written as a PPM to <PREFIX>_PRESENT_DUMP=<dir>
 * (frame-NNNNN.ppm), as the vulkan resolute's device layer does.
 */
#ifndef CTIL_SCREEN_H
#define CTIL_SCREEN_H

#include <stdint.h>

#include "ctilrt.h"

/* MODE 0 a window when a display is there, else offscreen; 1 a window; 2 offscreen -> 0, -2 no
 * window could be opened, -5 a display is there and this build has no window (no SDL3) */
int32_t CTIL_N(host_scr_open)(uint32_t width, uint32_t height, uint32_t mode);
/* pixel I of the next picture, R in the low byte, alpha in the top */
void CTIL_N(host_scr_put)(uint32_t i, uint32_t rgba);
/* the picture of WIDTH x HEIGHT pixels (rows packed) shown -> 0, or -1 */
int32_t CTIL_N(host_scr_show)(uint32_t width, uint32_t height);
/* 1 once the window was asked to close */
int32_t CTIL_N(host_scr_poll)(void);
/* the last picture shown as a PPM at PATH -> 0, or -1 */
int32_t CTIL_N(host_scr_dump)(const char *path);
void CTIL_N(host_scr_close)(void);

#endif
