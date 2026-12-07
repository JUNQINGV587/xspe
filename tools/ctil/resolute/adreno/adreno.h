/* adreno.h - the adreno resolute's functions (adreno.c): src/isa/adreno/kmd.lisp's defhosts.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The system calls an Adreno's kernel driver takes (msm DRM on Linux, KGSL on Android) and no more:
 * open, ioctl, mmap, over a block of bytes this file owns (the argument block). What the ioctls are
 * and what their structs hold is the description's (kmd.lisp). Off Linux every open answers -ENOSYS's
 * value (38) and the description says so.
 */
#ifndef CTIL_ADRENO_H
#define CTIL_ADRENO_H

#include <stdint.h>

#include "ctilrt.h"

/* open PATH (followed by N in decimal when N >= 0) read-write, close-on-exec: an fd, or -errno */
int32_t CTIL_N(host_adreno_open)(const char *path, int32_t n);
void CTIL_N(host_adreno_close)(int32_t fd);
/* ioctl(FD, REQUEST, the argument block): 0, or -errno (EINTR and EAGAIN retried) */
int32_t CTIL_N(host_adreno_ioctl)(int32_t fd, uint64_t request);
/* the argument block (4 KiB): cleared, written, read little-endian at a byte offset */
void CTIL_N(host_adreno_arg_clear)(void);
void CTIL_N(host_adreno_arg_set32)(uint32_t off, uint32_t v);
void CTIL_N(host_adreno_arg_set64)(uint32_t off, uint64_t v);
uint32_t CTIL_N(host_adreno_arg_get32)(uint32_t off);
uint64_t CTIL_N(host_adreno_arg_get64)(uint32_t off);
/* the block's address plus OFF: a pointer an argument struct holds */
uint64_t CTIL_N(host_adreno_arg_addr)(uint32_t off);
/* 1 when the block holds TEXT and a 0 at OFF */
uint32_t CTIL_N(host_adreno_arg_is)(uint32_t off, const char *text);
/* mmap(FD, OFFSET, SIZE), read-write, shared: a map number from 1, 0 when it fails (see _errno) */
uint32_t CTIL_N(host_adreno_map)(int32_t fd, uint64_t offset, uint64_t size);
void CTIL_N(host_adreno_unmap)(uint32_t map);
void CTIL_N(host_adreno_map_write32)(uint32_t map, uint64_t off, uint32_t v);
uint32_t CTIL_N(host_adreno_map_read32)(uint32_t map, uint64_t off);
/* the last failure's errno, and an errno's text printed (strerror) */
int32_t CTIL_N(host_adreno_errno)(void);
void CTIL_N(host_adreno_say_errno)(int32_t e);
/* the N bytes at OFF of the block printed as text */
void CTIL_N(host_adreno_say_arg)(uint32_t off, uint32_t n);
/* CLOCK_MONOTONIC in nanoseconds */
uint64_t CTIL_N(host_adreno_now_ns)(void);

#endif
