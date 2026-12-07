/* dos.h - the dos resolute: the host interfaces on MS-DOS, under the loader XSPE.COM.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The interface is the one every resolute gives: the declarations of ../unix/unix.h, with its
 * guest memory as one window (an i386 build's XSPE_HOST_MEM=window, CTIL_MEM_WINDOW bytes at
 * CTIL_N(mem)), so a machine needs no change. dos.c implements it over the loader's system
 * calls (tools/dosload/dosload.S, tools/dosload/README.md): memory from the loader's regions,
 * files through DOS, the clock, the console, the exit. A program built for it is a
 * freestanding i386 ELF linked at 0x80400000 (tools/dosload/dosprog.cmake): dosrt.c gives the C library
 * functions the generated C and the resolutes need.
 */
#ifndef CTIL_DOS_H
#define CTIL_DOS_H

#include <stdint.h>

/* guest memory's second views are the loader's page tables (X_ALIAS, dos.c), on 4 KiB pages: unix.h's 4 KiB
 * software table of aliased pages (CTIL_SOFT_ALIAS, for hosts whose pages are larger) is not used. unix.h would
 * choose 0 by itself on an i386 host; it is said here, and forcing it is refused */
#if defined(CTIL_FORCE_SOFT_ALIAS) && CTIL_FORCE_SOFT_ALIAS
#error "the dos resolute aliases pages in the loader's page tables (X_ALIAS): CTIL_FORCE_SOFT_ALIAS is not for it"
#endif
#undef CTIL_SOFT_ALIAS
#define CTIL_SOFT_ALIAS 0

#include "unix.h"

/* the loader's system calls (dosload.S): int $0x80, the arguments on the stack */
#define DOS_SYS_EXIT 1
#define DOS_SYS_READ 3
#define DOS_SYS_WRITE 4
#define DOS_SYS_OPEN 5
#define DOS_SYS_CLOSE 6
#define DOS_SYS_LSEEK 19
#define DOS_SYS_MKDIR 136
#define DOS_X_MAPPHYS 0x6F360001u
#define DOS_X_DMABUF 0x6F360002u
#define DOS_X_TSCHZ 0x6F360003u
#define DOS_X_CLOCK 0x6F360004u
#define DOS_X_MAPFILE 0x6F360005u
#define DOS_X_REGION 0x6F360006u
#define DOS_X_DISCARD 0x6F360007u
#define DOS_X_MEMINFO 0x6F360008u
#define DOS_X_TRAP 0x6F360009u
#define DOS_X_ATEXIT 0x6F360010u
#define DOS_X_ENV 0x6F360012u
#define DOS_X_ARGS 0x6F360013u
#define DOS_X_CLOCKHZ 0x6F360014u
#define DOS_X_ALIAS 0x6F360015u
#define DOS_X_UNALIAS 0x6F360016u
#define DOS_X_DOS 0x6F360017u

/* a system call: eax the result (edx the high word of X_CLOCK's) */
int32_t dos_sys(uint32_t n, uint32_t a0, uint32_t a1, uint32_t a2, uint32_t a3);
uint64_t dos_clock(void);

/* the voodoo primitives of src/isa/voodoo/host.lisp (vdpci.c) */
uint32_t CTIL_N(host_pci_find)(uint32_t vendor, uint32_t device);
uint32_t CTIL_N(host_pci_read32)(uint32_t address, uint32_t reg);
void CTIL_N(host_pci_write32)(uint32_t address, uint32_t reg, uint32_t v);
uint32_t CTIL_N(host_phys_map)(uint64_t phys, uint32_t bytes);
void CTIL_N(host_phys_unmap)(void);
void CTIL_N(host_vd_write32)(uint32_t offset, uint32_t v);
void CTIL_N(host_vd_write16)(uint32_t offset, uint32_t v);
uint32_t CTIL_N(host_vd_read32)(uint32_t offset);

/* the screen resolute's primitives (src/present/vdhosts.lisp; vdpci.c): on MS-DOS the card is the
 * display, so there is no picture of the reference to show; nothing kept, no shot */
int32_t CTIL_N(host_scr_open)(uint32_t width, uint32_t height, uint32_t mode);
void CTIL_N(host_scr_put)(uint32_t i, uint32_t rgba);
int32_t CTIL_N(host_scr_show)(uint32_t width, uint32_t height);
int32_t CTIL_N(host_scr_poll)(void);
int32_t CTIL_N(host_scr_dump)(const char *path);
void CTIL_N(host_scr_close)(void);

/* where the loader's regions put what the resolute owns (dos.c) */
#define DOS_MEM_BASE 0x40000000u  /* guest memory: CTIL_MEM_WINDOW bytes */
/* or (CTIL_MEM_REGIONS, a mask of 256 MiB regions of offsets) each region at its own address, as the unix
 * resolute's: CTIL_N(mem) is 0, an offset is its host address, region r at r << 28. A region whose place is
 * the loader's or the resolute's is refused: 8 (the alias of the low 4 MiB and the program), 9 and 10 (the
 * console's log, the stack), 11 (the code cache), 15 (X_MAPPHYS and the page tables). The wide space has no
 * place beside them. A guest access where no region is faults (the loader's report gives its address) */
#define DOS_REGIONS_ALLOWED 0x70FFu
#define DOS_WMEM_BASE 0xC0000000u /* the wide space, at most 768 MiB (to the loader's 0xF0000000) */
#define DOS_WMEM_MAX 0x30000000u
#define DOS_CODE_BASE 0xB0000000u /* the recompiler's code cache */
#define DOS_CODE_SIZE 0x08000000u /* 128 MiB, demand-paged */

/* the console (dos.c): bytes to fd 1, buffered to the end of a line */
void dos_puts(const char *s);
void dos_putc(int c);
void dos_flush(void);
/* a fatal error: the message, then exit 70 (EX_SOFTWARE) */
#if defined(__GNUC__)
__attribute__((noreturn))
#endif
void dos_fatal(const char *what, const char *where);
#if defined(__GNUC__)
__attribute__((noreturn))
#endif
void dos_exit(int status);
/* a setting: <PREFIX>_NAME from the command line's settings or the DOS environment */
const char *dos_getenv(const char *name);

#endif
