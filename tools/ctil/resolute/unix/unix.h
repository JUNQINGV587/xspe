/* unix.h - the unix resolute: host interfaces on POSIX (FreeBSD, Linux).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Every defhost of the description that this resolute provides is defined
 * here, inline where it is on a hot path (guest memory).
 */
#ifndef CTIL_UNIX_H
#define CTIL_UNIX_H

#include <stdint.h>

#include "ps3rt.h"

/* console (src/core/console.lisp) */
void ctil_host_write_string(const char *s);
void ctil_host_write_dec(int64_t x);
void ctil_host_write_udec(uint64_t x);
void ctil_host_write_hex(uint64_t x, uint8_t digits);
void ctil_host_newline(void);

/* the PPU timebase (src/isa/ppc/branch.lisp): 79.8 MHz, monotonic */
uint64_t ctil_host_timebase(void);

/* the loader (src/sys/ps3/loader/hosts.lisp): host files read into guest memory,
 * the command line, the user's disc key and NPDRM licenses */
int32_t ctil_host_file_open(uint32_t path, uint32_t len);
int64_t ctil_host_file_size(uint32_t h);
int64_t ctil_host_file_read(uint32_t h, uint64_t off, uint32_t ea, uint32_t n);
int32_t ctil_host_file_close(uint32_t h);
void ctil_host_write_bytes(uint32_t ea, uint32_t len);
int32_t ctil_host_arg(uint32_t i, uint32_t ea, uint32_t max);
int32_t ctil_host_disc_key(uint32_t ea);
int32_t ctil_host_npdrm_license(uint32_t cid, uint32_t ea);

/* the HLE firmware (src/sys/ps3/lv2/hosts.lisp, fsdir.lisp, audio.lisp): the log,
 * the console, clocks, pads, the guest file system below a sandbox root
 * ($LPS3_FS_ROOT, default ./lps3-fs; /dev_bdvd from $LPS3_BDVD and
 * /app_home from $LPS3_APP_HOME when set) and the audio sink
 * ($LPS3_AUDIO_OUT: raw 48 kHz stereo s16le, else the samples are dropped) */
void ctil_host_hle_log(uint32_t what, const char *module, const char *name, uint32_t id);
uint32_t ctil_host_tty_write(uint32_t ch, uint32_t ea, uint32_t len);
uint64_t ctil_host_time_usec(uint32_t clock);
void ctil_host_process_exit(int32_t status);
uint64_t ctil_host_pad_state(uint32_t port);
int32_t ctil_host_fs_open(uint32_t path, uint32_t len, uint32_t flags);
int32_t ctil_host_fs_close(uint32_t h);
int64_t ctil_host_fs_read(uint32_t h, uint32_t ea, uint64_t n);
int64_t ctil_host_fs_write(uint32_t h, uint32_t ea, uint64_t n);
int64_t ctil_host_fs_seek(uint32_t h, int64_t off, uint32_t whence);
int64_t ctil_host_fs_size(uint32_t h);
int64_t ctil_host_fs_stat(uint32_t path, uint32_t len);
int32_t ctil_host_fs_mkdir(uint32_t path, uint32_t len);
int32_t ctil_host_fs_unlink(uint32_t path, uint32_t len);
int32_t ctil_host_fs_rmdir(uint32_t path, uint32_t len);
int32_t ctil_host_fs_rename(uint32_t from, uint32_t flen, uint32_t to, uint32_t tlen);
int32_t ctil_host_fs_dirent(uint32_t path, uint32_t len, uint32_t index, uint32_t name, uint32_t max);
int64_t ctil_host_fs_mtime(uint32_t path, uint32_t len);
int32_t ctil_host_fs_ftruncate(uint32_t h, uint64_t size);
void ctil_host_audio_block(uint32_t port, uint32_t ea, uint32_t channels, uint32_t level);
void ctil_host_audio_period(uint64_t counter);

/* the recompiler's code cache (src/rec/hosts.lisp): an executable region,
 * written while read-write, run while read-execute */
void ctil_host_code_reset(void);
uint32_t ctil_host_code_commit(const uint8_t *buf, uint32_t len);
uint32_t ctil_host_code_run(uint32_t entry, void *cpu);

/* guest main memory (src/core/mem.lisp): 4 GiB reserved at start-up */
extern uint8_t *lps3_mem;

static inline uint8_t ctil_host_mem_read8(uint32_t ea) { return lps3_mem[ea]; }
static inline void ctil_host_mem_write8(uint32_t ea, uint8_t v) { lps3_mem[ea] = v; }

static inline uint16_t ctil_host_mem_read16(uint32_t ea)
{
	return (uint16_t)((unsigned)lps3_mem[ea] << 8 | lps3_mem[(uint32_t)(ea + 1)]);
}

static inline uint32_t ctil_host_mem_read32(uint32_t ea)
{
	return (uint32_t)ctil_host_mem_read16(ea) << 16 | ctil_host_mem_read16((uint32_t)(ea + 2));
}

static inline uint64_t ctil_host_mem_read64(uint32_t ea)
{
	return (uint64_t)ctil_host_mem_read32(ea) << 32 | ctil_host_mem_read32((uint32_t)(ea + 4));
}

static inline void ctil_host_mem_write16(uint32_t ea, uint16_t v)
{
	lps3_mem[ea] = (uint8_t)(v >> 8);
	lps3_mem[(uint32_t)(ea + 1)] = (uint8_t)v;
}

static inline void ctil_host_mem_write32(uint32_t ea, uint32_t v)
{
	ctil_host_mem_write16(ea, (uint16_t)(v >> 16));
	ctil_host_mem_write16((uint32_t)(ea + 2), (uint16_t)v);
}

static inline void ctil_host_mem_write64(uint32_t ea, uint64_t v)
{
	ctil_host_mem_write32(ea, (uint32_t)(v >> 32));
	ctil_host_mem_write32((uint32_t)(ea + 4), (uint32_t)v);
}

static inline lps3_u128 ctil_host_mem_read128(uint32_t ea)
{
	return lps3_mk128(ctil_host_mem_read64(ea), ctil_host_mem_read64((uint32_t)(ea + 8)));
}

static inline void ctil_host_mem_write128(uint32_t ea, lps3_u128 v)
{
	ctil_host_mem_write64(ea, v.hi);
	ctil_host_mem_write64((uint32_t)(ea + 8), v.lo);
}

#endif
