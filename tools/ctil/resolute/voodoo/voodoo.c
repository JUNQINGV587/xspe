/* voodoo.c - the voodoo resolute: a 3dfx card's BAR0 mapped through PCI.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * src/isa/voodoo/host.lisp's defhosts on FreeBSD: the card found by
 * PCIOCGETCONF on /dev/pci (vendor 0x121A, the model's device), its BAR0
 * (16 MiB: [SST1] 4) mapped from /dev/mem, initEnable (config 0x40) set to
 * 3 ([SST1] 6). Needs root. Elsewhere, or without a card, host_vd_open
 * answers 0 and the build uses the reference Voodoo.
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

static volatile uint32_t *vd_bar;

uint32_t CTIL_N(host_vd_open)(uint32_t device)
{
    struct pci_conf_io pc;
    struct pci_match_conf pat;
    struct pci_conf conf[4];
    struct pci_io io;
    int fd, mem;
    uint64_t base;
    void *p;

    if (vd_bar)
        return 1;
    fd = open("/dev/pci", O_RDWR);
    if (fd < 0)
        return 0;
    memset(&pc, 0, sizeof pc);
    memset(&pat, 0, sizeof pat);
    pat.pc_vendor = 0x121A;
    pat.pc_device = (uint16_t)device;
    pat.flags = PCI_GETCONF_MATCH_VENDOR | PCI_GETCONF_MATCH_DEVICE;
    pc.pat_buf_len = sizeof pat;
    pc.num_patterns = 1;
    pc.patterns = &pat;
    pc.match_buf_len = sizeof conf;
    pc.matches = conf;
    if (ioctl(fd, PCIOCGETCONF, &pc) < 0 || pc.num_matches == 0) {
        close(fd);
        return 0;
    }
    memset(&io, 0, sizeof io);
    io.pi_sel = conf[0].pc_sel;
    io.pi_reg = 0x10;                   /* BAR0 */
    io.pi_width = 4;
    if (ioctl(fd, PCIOCREAD, &io) < 0) {
        close(fd);
        return 0;
    }
    base = io.pi_data & ~(uint64_t)0xF;
    io.pi_reg = 0x40;                   /* initEnable */
    io.pi_data = 3;
    ioctl(fd, PCIOCWRITE, &io);
    close(fd);
    mem = open("/dev/mem", O_RDWR);
    if (mem < 0)
        return 0;
    p = mmap(NULL, 16u << 20, PROT_READ | PROT_WRITE, MAP_SHARED, mem, (off_t)base);
    close(mem);
    if (p == MAP_FAILED)
        return 0;
    vd_bar = p;
    return 1;
}

void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v)
{
    if (vd_bar)
        vd_bar[offset >> 2] = v;
}

uint32_t CTIL_N(host_vd_read32)(uint32_t offset)
{
    return vd_bar ? vd_bar[offset >> 2] : 0;
}

void CTIL_N(host_vd_close)(void)
{
    if (vd_bar)
        munmap((void *)vd_bar, 16u << 20);
    vd_bar = NULL;
}
#else
uint32_t CTIL_N(host_vd_open)(uint32_t device) { (void)device; return 0; }
void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v) { (void)offset; (void)v; }
uint32_t CTIL_N(host_vd_read32)(uint32_t offset) { (void)offset; return 0; }
void CTIL_N(host_vd_close)(void) {}
#endif
