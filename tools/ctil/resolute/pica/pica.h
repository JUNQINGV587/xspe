/* pica.h - the pica resolute's functions (pica.c): src/isa/pica/host.lisp's defhosts.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * A PICA200 reached through the 3DS's GSP: linear memory, the CPU's cache flushed over it, a
 * command list run, P3D waited for, a colour buffer copied to the screen. Here (unix) there is
 * no such GPU: every call answers "none" and the presenter runs the reference PICA200.
 */
#ifndef CTIL_PICA_H
#define CTIL_PICA_H

#include <stdint.h>

#include "ctilrt.h"

/* 0 a GPU is there, -1 none */
int32_t CTIL_N(host_pica_open)(void);
/* the physical address of BYTES of linear memory, 0 none */
uint32_t CTIL_N(host_pica_alloc)(uint32_t bytes);
void CTIL_N(host_pica_write32)(uint32_t pa, uint32_t v);
uint32_t CTIL_N(host_pica_read32)(uint32_t pa);
/* the CPU's writes at PA seen by the GPU (GSPGPU_FlushDataCache) */
void CTIL_N(host_pica_flush)(uint32_t pa, uint32_t bytes);
/* the command list of BYTES at PA run (GX_ProcessCommandList) -> 0, or -1 */
int32_t CTIL_N(host_pica_submit)(uint32_t pa, uint32_t bytes);
/* until the list's end raised P3D (gspWaitForP3D) */
void CTIL_N(host_pica_wait)(void);
/* the colour buffer at PA to the top screen (GX_DisplayTransfer) -> 0, or -1 */
int32_t CTIL_N(host_pica_display)(uint32_t pa, uint32_t width, uint32_t height, uint32_t format);
void CTIL_N(host_pica_close)(void);

#endif
