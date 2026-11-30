/* hlehost.c - weak HLE host functions for lowering tests, after the Lisp references.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Deterministic like src/hle/hosts.lisp: a simulated clock advancing 1 ms
 * per query, no pad buttons, no files.
 */
#include <inttypes.h>
#include <stdio.h>

#include "hlehost.h"

extern uint8_t *lps3_mem;

#define WEAK __attribute__((weak))

WEAK void ctil_host_hle_log(uint32_t what, const char *module, const char *name, uint32_t id)
{
	switch (what) {
	case 0: printf("hle: unknown NID %s 0x%08" PRIX32 "\n", module, id); break;
	case 1: printf("hle: TODO %s::%s (0x%08" PRIX32 ")\n", module, name, id); break;
	case 2: printf("lv2: unknown syscall %" PRIu32 "\n", id); break;
	default: printf("lv2: TODO syscall %" PRIu32 " %s\n", id, name); break;
	}
}

WEAK uint32_t ctil_host_tty_write(uint32_t ch, uint32_t ea, uint32_t len)
{
	(void)ch;
	for (uint32_t i = 0; i < len; i++)
		putchar(lps3_mem[(uint32_t)(ea + i)]);
	return len;
}

static uint64_t ref_clock_usec;

WEAK uint64_t ctil_host_time_usec(uint32_t clock)
{
	ref_clock_usec += 1000;
	return clock == 0 ? ref_clock_usec : UINT64_C(1700000000000000) + ref_clock_usec;
}

WEAK void ctil_host_process_exit(int32_t status) { printf("process exit %" PRId32 "\n", status); }
WEAK uint64_t ctil_host_pad_state(uint32_t port) { return port == 0 ? UINT64_C(1) << 32 : 0; }
WEAK int32_t ctil_host_fs_open(uint32_t path, uint32_t len, uint32_t flags) { (void)path; (void)len; (void)flags; return -1; }
WEAK int32_t ctil_host_fs_close(uint32_t h) { (void)h; return -4; }
WEAK int64_t ctil_host_fs_read(uint32_t h, uint32_t ea, uint64_t n) { (void)h; (void)ea; (void)n; return -4; }
WEAK int64_t ctil_host_fs_write(uint32_t h, uint32_t ea, uint64_t n) { (void)h; (void)ea; (void)n; return -4; }
WEAK int64_t ctil_host_fs_seek(uint32_t h, int64_t off, uint32_t whence) { (void)h; (void)off; (void)whence; return -4; }
WEAK int64_t ctil_host_fs_size(uint32_t h) { (void)h; return -4; }
WEAK int64_t ctil_host_fs_stat(uint32_t path, uint32_t len) { (void)path; (void)len; return -1; }
WEAK int32_t ctil_host_fs_mkdir(uint32_t path, uint32_t len) { (void)path; (void)len; return -1; }
