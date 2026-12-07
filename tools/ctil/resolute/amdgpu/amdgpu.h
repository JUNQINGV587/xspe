/* amdgpu.h - the amdgpu resolute's functions (amdgpu.c): src/isa/rdna/kmd.lisp's defhosts.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The system calls Linux's amdgpu DRM kernel driver takes, with no Mesa, no libdrm, no ROCm and no HSA:
 * open, close, ioctl, mmap, over an 8 KiB block of bytes this file owns (the argument block). What the
 * ioctls are and what their structs hold is the description's (src/isa/rdna/kmd.lisp). Off Linux every
 * open answers -ENOSYS's value (38) and the description says so.
 */
#ifndef CTIL_AMDGPU_H
#define CTIL_AMDGPU_H

#include <stdint.h>

#include "ctilrt.h"

/* open PATH (followed by N in decimal when N >= 0) read-write, close-on-exec: an fd, or -errno */
int32_t CTIL_N(host_amdgpu_open)(const char *path, int32_t n);
/* open the device named by CTIL_ENV("AMDGPU_DEVICE"), or -ENOENT when unset */
int32_t CTIL_N(host_amdgpu_open_env)(void);
void CTIL_N(host_amdgpu_close)(int32_t fd);
/* ioctl(FD, REQUEST, the argument block): 0, or -errno (EINTR and EAGAIN retried) */
int32_t CTIL_N(host_amdgpu_ioctl)(int32_t fd, uint64_t request);
/* the argument block (8 KiB): cleared, written, read little-endian at a byte offset */
void CTIL_N(host_amdgpu_arg_clear)(void);
void CTIL_N(host_amdgpu_arg_set32)(uint32_t off, uint32_t v);
void CTIL_N(host_amdgpu_arg_set64)(uint32_t off, uint64_t v);
uint32_t CTIL_N(host_amdgpu_arg_get32)(uint32_t off);
uint64_t CTIL_N(host_amdgpu_arg_get64)(uint32_t off);
/* the block's address plus OFF: a pointer an argument struct holds */
uint64_t CTIL_N(host_amdgpu_arg_addr)(uint32_t off);
/* 1 when the block holds TEXT and a 0 at OFF */
uint32_t CTIL_N(host_amdgpu_arg_is)(uint32_t off, const char *text);
/* mmap(FD, OFFSET, SIZE), read-write, shared: a map number from 1, 0 when it fails (see _errno) */
uint32_t CTIL_N(host_amdgpu_map)(int32_t fd, uint64_t offset, uint64_t size);
void CTIL_N(host_amdgpu_unmap)(uint32_t map);
void CTIL_N(host_amdgpu_map_write32)(uint32_t map, uint64_t off, uint32_t v);
void CTIL_N(host_amdgpu_map_write64)(uint32_t map, uint64_t off, uint64_t v);
uint32_t CTIL_N(host_amdgpu_map_read32)(uint32_t map, uint64_t off);
uint64_t CTIL_N(host_amdgpu_map_read64)(uint32_t map, uint64_t off);
/* the last failure's errno, and an errno's text printed (strerror) */
int32_t CTIL_N(host_amdgpu_errno)(void);
void CTIL_N(host_amdgpu_say_errno)(int32_t e);
/* the N bytes at OFF of the block printed as text */
void CTIL_N(host_amdgpu_say_arg)(uint32_t off, uint32_t n);
/* CLOCK_MONOTONIC in nanoseconds */
uint64_t CTIL_N(host_amdgpu_now_ns)(void);

#endif
