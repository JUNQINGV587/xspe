/* voodoo.h - the voodoo resolute's functions (voodoo.c): src/isa/voodoo/host.lisp's defhosts.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The same functions the dos resolute provides (dos.h); here for a build on FreeBSD (ctil -R
 * unix,voodoo, or -include in a test that lowers the Voodoo's display).
 */
#ifndef CTIL_VOODOO_H
#define CTIL_VOODOO_H

#include <stdint.h>

#include "ctilrt.h"

uint32_t CTIL_N(host_pci_find)(uint32_t vendor, uint32_t device);
uint32_t CTIL_N(host_pci_read32)(uint32_t address, uint32_t reg);
void CTIL_N(host_pci_write32)(uint32_t address, uint32_t reg, uint32_t v);
uint32_t CTIL_N(host_phys_map)(uint64_t phys, uint32_t bytes);
void CTIL_N(host_phys_unmap)(void);
void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v);
/* a 16-bit write (one LFB pixel of a 16-bit format: [SST1] 5.20, the byte lanes) */
void CTIL_N(host_vd_write16)(uint32_t offset, uint32_t v);
uint32_t CTIL_N(host_vd_read32)(uint32_t offset);

#endif
