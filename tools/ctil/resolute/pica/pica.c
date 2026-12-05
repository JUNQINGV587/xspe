/* pica.c - the pica resolute on unix: there is no PICA200 here.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * src/isa/pica/host.lisp describes the steps. A 3DS resolute gives each call with one libctru
 * call ([LIBCTRU] in docs/refs.md, *unverified*): gspInit, linearAlloc (osConvertVirtToPhys
 * for the address), GSPGPU_FlushDataCache, GX_ProcessCommandList, gspWaitForP3D,
 * GX_DisplayTransfer, gspExit. On unix every call answers "none", and the presenter draws with
 * the reference PICA200 in its own memory (src/isa/pica/raster.lisp).
 */
#include <stdint.h>

#include "ctilrt.h"
#include "pica.h"

int32_t CTIL_N(host_pica_open)(void) { return -1; }
uint32_t CTIL_N(host_pica_alloc)(uint32_t bytes) { (void)bytes; return 0; }
void CTIL_N(host_pica_write32)(uint32_t pa, uint32_t v) { (void)pa; (void)v; }
uint32_t CTIL_N(host_pica_read32)(uint32_t pa) { (void)pa; return 0; }
void CTIL_N(host_pica_flush)(uint32_t pa, uint32_t bytes) { (void)pa; (void)bytes; }
int32_t CTIL_N(host_pica_submit)(uint32_t pa, uint32_t bytes) { (void)pa; (void)bytes; return -1; }
void CTIL_N(host_pica_wait)(void) {}
int32_t CTIL_N(host_pica_display)(uint32_t pa, uint32_t width, uint32_t height, uint32_t format)
{
    (void)pa; (void)width; (void)height; (void)format;
    return -1;
}
void CTIL_N(host_pica_close)(void) {}
