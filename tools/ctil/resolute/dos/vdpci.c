/* vdpci.c - the voodoo primitives (src/isa/voodoo/host.lisp) on MS-DOS: PCI configuration
 * space through either mechanism of [PCI21] 3.7.4 (the program runs with IOPL 3 under the
 * loader), and the card's memory mapped uncached by the loader (X_MAPPHYS: 4 KiB pages with PCD
 * and PWT).
 *   mechanism #1: the dword 0x80000000 | bus << 16 | device << 11 | function << 8 | register
 *                 to port 0xCF8, the data at 0xCFC
 *   mechanism #2: 0xF0 | function << 1 to port 0xCF8 (the key: non-zero opens the space), the
 *                 bus to 0xCFA, the data at port 0xC000 | device << 8 | register (devices 0-15
 *                 only), 0 to 0xCF8 after
 * Which one the board has is found once, as [PCI21] 3.7.4 says software finds it: 0x80000000
 * written to 0xCF8 as a dword reads back from a mechanism #1 board; a mechanism #2 board reads
 * back the 0 bytes written to 0xCF8 and 0xCFA. 86Box's Intel Classic/PCI (i420TX) has #2 only
 * ([86BOX] src/pci.c, src/machine/m_at_socket3_pci.c). [OPTN64] core/dos/voodoo.s scans bus 0
 * with #1 only.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdint.h>

#include "ctilrt.h"
#include "dos.h"

static volatile uint32_t *window;

static void outl(uint16_t port, uint32_t v) { __asm__ __volatile__("outl %0, %1" : : "a"(v), "Nd"(port)); }
static void outb(uint16_t port, uint8_t v) { __asm__ __volatile__("outb %0, %1" : : "a"(v), "Nd"(port)); }

static uint32_t inl(uint16_t port)
{
	uint32_t v;
	__asm__ __volatile__("inl %1, %0" : "=a"(v) : "Nd"(port));
	return v;
}

static uint8_t inb(uint16_t port)
{
	uint8_t v;
	__asm__ __volatile__("inb %1, %0" : "=a"(v) : "Nd"(port));
	return v;
}

/* the board's mechanism: 0 not found yet, 1, 2, or 3 none */
static uint8_t mech;

static void find_mech(void)
{
	uint32_t old;
	outb(0xCFB, 1); /* (a board that has both: #1, through its PMC bit) */
	old = inl(0xCF8);
	outl(0xCF8, 0x80000000u);
	if (inl(0xCF8) == 0x80000000u) {
		outl(0xCF8, old);
		mech = 1;
		return;
	}
	outl(0xCF8, old);
	outb(0xCF8, 0);
	outb(0xCFA, 0);
	mech = inb(0xCF8) == 0 && inb(0xCFA) == 0 ? 2 : 3;
}

/* the port of configuration dword REG of the function at A (bus 23:16, device 15:11, function
 * 10:8), its space opened; 0 when the mechanism cannot reach it */
static uint16_t cfg_open(uint32_t a, uint32_t reg)
{
	if (!mech)
		find_mech();
	if (mech == 1) {
		outl(0xCF8, 0x80000000u | (a & 0x00FFFF00u) | (reg & 0xFCu));
		return 0xCFC;
	}
	if (mech == 2 && ((a >> 11) & 31) < 16) {
		outb(0xCF8, (uint8_t)(0xF0 | ((a >> 8) & 7) << 1));
		outb(0xCFA, (uint8_t)(a >> 16));
		return (uint16_t)(0xC000 | ((a >> 11) & 15) << 8 | (reg & 0xFCu));
	}
	return 0;
}

static void cfg_close(void)
{
	if (mech == 2)
		outb(0xCF8, 0);
}

static uint32_t cfg_read(uint32_t a, uint32_t reg)
{
	uint16_t port = cfg_open(a, reg);
	uint32_t v = port ? inl(port) : 0xFFFFFFFFu;
	cfg_close();
	return v;
}

uint32_t CTIL_N(host_pci_find)(uint32_t vendor, uint32_t device)
{
	uint32_t a, want = (device & 0xFFFFu) << 16 | (vendor & 0xFFFFu);
	for (a = 0; a < 0x10000u; a += 0x100u)
		if (cfg_read(a, 0) == want)
			return a;
	return 0xFFFFFFFFu;
}

uint32_t CTIL_N(host_pci_read32)(uint32_t a, uint32_t reg) { return cfg_read(a, reg); }

void CTIL_N(host_pci_write32)(uint32_t a, uint32_t reg, uint32_t v)
{
	uint16_t port = cfg_open(a, reg);
	if (port)
		outl(port, v);
	cfg_close();
}

uint32_t CTIL_N(host_phys_map)(uint64_t phys, uint32_t bytes)
{
	int32_t va;
	if (phys >> 32)
		return 0;
	va = dos_sys(DOS_X_MAPPHYS, (uint32_t)phys, bytes, 0, 0);
	if (va == 0)
		return 0;
	window = (volatile uint32_t *)(uintptr_t)(uint32_t)va;
	return 1;
}

/* the loader's windows stay mapped to the end of the run (it has no unmap) */
void CTIL_N(host_phys_unmap)(void) { window = 0; }

void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v)
{
	if (window)
		window[offset >> 2] = v;
}

void CTIL_N(host_vd_write16)(uint32_t offset, uint32_t v)
{
	if (window)
		((volatile uint16_t *)window)[offset >> 1] = (uint16_t)v;
}

uint32_t CTIL_N(host_vd_read32)(uint32_t offset) { return window ? window[offset >> 2] : 0; }

/* the screen resolute's primitives: the card drives the monitor (dos.h) */
int32_t
CTIL_N(host_scr_open)(uint32_t width, uint32_t height, uint32_t mode)
{
	(void)width;
	(void)height;
	(void)mode;
	return 0;
}

void
CTIL_N(host_scr_put)(uint32_t i, uint32_t rgba)
{
	(void)i;
	(void)rgba;
}

int32_t
CTIL_N(host_scr_show)(uint32_t width, uint32_t height)
{
	(void)width;
	(void)height;
	return 0;
}

int32_t
CTIL_N(host_scr_poll)(void)
{
	return 0;
}

int32_t
CTIL_N(host_scr_dump)(const char *path)
{
	(void)path;
	return -1;
}

void
CTIL_N(host_scr_close)(void)
{
}
