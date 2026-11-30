/* hlehost.c - test-only, deterministic versions of the HLE's host interfaces
 * (see hlehost.h): the references' behaviour with an empty file system (no
 * file exists; a created one stays empty) and the simulated clock.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include <stdio.h>
#include <string.h>

#include "hlehost.h"

#define WEAK __attribute__((weak))

extern uint8_t *lps3_mem;

WEAK void ctil_host_hle_log(uint32_t what, const char *module, const char *name, uint32_t id)
{
	switch (what) {
	case 0: printf("hle: unknown NID %s 0x%08X\n", module, (unsigned)id); break;
	case 1: printf("hle: TODO %s::%s (0x%08X)\n", module, name, (unsigned)id); break;
	case 2: printf("lv2: unknown syscall %u\n", (unsigned)id); break;
	default: printf("lv2: TODO syscall %u %s\n", (unsigned)id, name); break;
	}
}

WEAK uint32_t ctil_host_tty_write(uint32_t ch, uint32_t ea, uint32_t len)
{
	uint32_t i;
	(void)ch;
	for (i = 0; i < len; i++)
		putchar(lps3_mem[(uint32_t)(ea + i)]);
	return len;
}

static uint64_t clock_usec;

WEAK uint64_t ctil_host_time_usec(uint32_t clock)
{
	clock_usec += 1000;
	return clock == 0 ? clock_usec : UINT64_C(1700000000000000) + clock_usec;
}

WEAK void ctil_host_process_exit(int32_t status) { printf("process exit %d\n", (int)status); }

WEAK uint64_t ctil_host_pad_state(uint32_t port) { return port == 0 ? (uint64_t)1 << 32 : 0; }

static int is_mount(uint32_t path, uint32_t len)
{
	static const char *const dirs[] = {"/dev_hdd0", "/dev_hdd1", "/dev_bdvd", "/app_home", "/dev_usb000"};
	size_t i;
	for (i = 0; i < sizeof dirs / sizeof dirs[0]; i++)
		if (strlen(dirs[i]) == len && !memcmp(lps3_mem + path, dirs[i], len))
			return 1;
	return 0;
}

static uint8_t fs_open_h[32];

WEAK int32_t ctil_host_fs_open(uint32_t path, uint32_t len, uint32_t flags)
{
	int h;
	if (is_mount(path, len))
		return -3;
	if (!(flags & 0100))
		return -1;
	for (h = 0; h < 32 && fs_open_h[h]; h++)
		;
	if (h == 32)
		return -6;
	fs_open_h[h] = 1;
	return h;
}

WEAK int32_t ctil_host_fs_close(uint32_t h)
{
	if (h >= 32 || !fs_open_h[h])
		return -4;
	fs_open_h[h] = 0;
	return 0;
}

WEAK int64_t ctil_host_fs_read(uint32_t h, uint32_t ea, uint64_t n)
{
	(void)ea, (void)n;
	return h < 32 && fs_open_h[h] ? 0 : -4;
}

WEAK int64_t ctil_host_fs_write(uint32_t h, uint32_t ea, uint64_t n)
{
	(void)ea;
	return h < 32 && fs_open_h[h] ? (int64_t)n : -4;
}

WEAK int64_t ctil_host_fs_seek(uint32_t h, int64_t off, uint32_t whence)
{
	(void)whence;
	if (h >= 32 || !fs_open_h[h])
		return -4;
	return off < 0 ? -7 : off;
}

WEAK int64_t ctil_host_fs_size(uint32_t h) { return h < 32 && fs_open_h[h] ? 0 : -4; }

WEAK int64_t ctil_host_fs_stat(uint32_t path, uint32_t len) { return is_mount(path, len) ? -3 : -1; }

WEAK int32_t ctil_host_fs_mkdir(uint32_t path, uint32_t len) { return is_mount(path, len) ? -2 : 0; }
