/* voodoo.c - the voodoo resolute on FreeBSD: PCI configuration space and a physical window.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The primitives of src/isa/voodoo/host.lisp, which describes the steps (find the card,
 * BAR0, initEnable, map). Here: /dev/pci (PCIOCGETCONF, PCIOCREAD, PCIOCWRITE) and /dev/mem
 * (mmap). Needs root. An MS-DOS resolute provides the same functions with configuration
 * mechanism #1 (ports 0xCF8/0xCFC) and its DOS extender's physical mapping.
 * Elsewhere every function answers "no card".
 */
#include <stdint.h>
#include <stddef.h>

#include "ctilrt.h"

#ifdef __FreeBSD__
#include <fcntl.h>
#include <string.h>
#include <sys/types.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/pciio.h>
#include <unistd.h>

static volatile uint32_t *window;
static size_t window_bytes;

/* an address as mechanism #1 writes it: bus 23:16, device 15:11, function 10:8 */
static struct pcisel sel_of(uint32_t a)
{
    struct pcisel s;
    memset(&s, 0, sizeof s);
    s.pc_bus = (a >> 16) & 0xFF;
    s.pc_dev = (a >> 11) & 0x1F;
    s.pc_func = (a >> 8) & 7;
    return s;
}

uint32_t CTIL_N(host_pci_find)(uint32_t vendor, uint32_t device)
{
    struct pci_conf_io pc;
    struct pci_match_conf pat;
    struct pci_conf conf[4];
    int fd = open("/dev/pci", O_RDONLY);

    if (fd < 0)
        return 0xFFFFFFFFu;
    memset(&pc, 0, sizeof pc);
    memset(&pat, 0, sizeof pat);
    pat.pc_vendor = (uint16_t)vendor;
    pat.pc_device = (uint16_t)device;
    pat.flags = PCI_GETCONF_MATCH_VENDOR | PCI_GETCONF_MATCH_DEVICE;
    pc.pat_buf_len = sizeof pat;
    pc.num_patterns = 1;
    pc.patterns = &pat;
    pc.match_buf_len = sizeof conf;
    pc.matches = conf;
    if (ioctl(fd, PCIOCGETCONF, &pc) < 0 || pc.num_matches == 0) {
        close(fd);
        return 0xFFFFFFFFu;
    }
    close(fd);
    return ((uint32_t)conf[0].pc_sel.pc_bus << 16) | ((uint32_t)conf[0].pc_sel.pc_dev << 11)
        | ((uint32_t)conf[0].pc_sel.pc_func << 8);
}

static int pci_io(uint32_t a, uint32_t reg, uint32_t *v, unsigned long op)
{
    struct pci_io io;
    int fd = open("/dev/pci", O_RDWR), r;

    if (fd < 0)
        return -1;
    memset(&io, 0, sizeof io);
    io.pi_sel = sel_of(a);
    io.pi_reg = (int)reg;
    io.pi_width = 4;
    io.pi_data = *v;
    r = ioctl(fd, op, &io);
    close(fd);
    *v = io.pi_data;
    return r;
}

uint32_t CTIL_N(host_pci_read32)(uint32_t a, uint32_t reg)
{
    uint32_t v = 0;
    return pci_io(a, reg, &v, PCIOCREAD) < 0 ? 0 : v;
}

void CTIL_N(host_pci_write32)(uint32_t a, uint32_t reg, uint32_t v)
{
    pci_io(a, reg, &v, PCIOCWRITE);
}

uint32_t CTIL_N(host_phys_map)(uint64_t phys, uint32_t bytes)
{
    int mem = open("/dev/mem", O_RDWR);
    void *p;

    if (mem < 0)
        return 0;
    p = mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, mem, (off_t)phys);
    close(mem);
    if (p == MAP_FAILED)
        return 0;
    window = p;
    window_bytes = bytes;
    return 1;
}

void CTIL_N(host_phys_unmap)(void)
{
    if (window)
        munmap((void *)window, window_bytes);
    window = NULL;
}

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

uint32_t CTIL_N(host_vd_read32)(uint32_t offset)
{
    return window ? window[offset >> 2] : 0;
}
#else
uint32_t CTIL_N(host_pci_find)(uint32_t vendor, uint32_t device) { (void)vendor; (void)device; return 0xFFFFFFFFu; }
uint32_t CTIL_N(host_pci_read32)(uint32_t a, uint32_t reg) { (void)a; (void)reg; return 0; }
void CTIL_N(host_pci_write32)(uint32_t a, uint32_t reg, uint32_t v) { (void)a; (void)reg; (void)v; }
uint32_t CTIL_N(host_phys_map)(uint64_t phys, uint32_t bytes) { (void)phys; (void)bytes; return 0; }
void CTIL_N(host_phys_unmap)(void) {}
void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v) { (void)offset; (void)v; }
void CTIL_N(host_vd_write16)(uint32_t offset, uint32_t v) { (void)offset; (void)v; }
uint32_t CTIL_N(host_vd_read32)(uint32_t offset) { (void)offset; return 0; }
#endif
