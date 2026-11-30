/* hlehost.h - the HLE's host interfaces (src/hle/hosts.lisp) for lowering tests.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Until the unix resolute implements them, tests that lower the HLE
 * dispatcher force-include this header and link hlehost.c, whose weak
 * definitions follow the Lisp references (and give way to a resolute's).
 */
#ifndef LPS3_TEST_HLEHOST_H
#define LPS3_TEST_HLEHOST_H
#include <stdint.h>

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

#endif
