/* hsa.h - the hsa resolute's functions (hsa.c): src/isa/rdna/host.lisp's defhosts.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * An AMD GPU reached through ROCm's HSA runtime (ROCr): the runtime opened with dlopen, its first GPU
 * agent, one queue whose dispatches are timed by the GPU; code objects of ours loaded (src/isa/rdna/elf.lisp),
 * buffers in system memory (the CPU reads and writes them) or in the GPU's own, a kernel run on up to three of
 * them and waited for. Handles are small numbers from 1; 0 is "none". A call that fails says why on stderr,
 * with the runtime's words, and returns its failure value. Nothing here needs ROCm's headers: hsa.c does.
 */
#ifndef CTIL_HSA_H
#define CTIL_HSA_H

#include <stdint.h>

#include "ctilrt.h"

/* 0: the runtime (CTIL_ENV("HSA_RUNTIME"), else libhsa-runtime64.so.1), /dev/kfd, a GPU agent and its queue
 * are up; -1 none, said on stderr (again until one opens) */
int32_t CTIL_N(host_hsa_open)(void);
/* the agent's processor, its name's digits read in hex ("gfx1031": 0x1031); 0 before host_hsa_open */
uint32_t CTIL_N(host_hsa_gfx)(void);
/* the code object of BYTES' first N bytes loaded on the agent -> its kernel "xspe_main"'s handle; 0 refused */
uint32_t CTIL_N(host_hsa_load)(uint8_t *bytes, uint32_t n);
void CTIL_N(host_hsa_unload)(uint32_t kernel);
/* a buffer of BYTES: PLACE 0 system memory (host_hsa_read32 and write32 reach it), 1 the GPU's own (only
 * host_hsa_copy and the kernels do) -> its handle; 0 none */
uint32_t CTIL_N(host_hsa_alloc)(uint32_t bytes, uint32_t place);
void CTIL_N(host_hsa_free)(uint32_t buffer);
/* word INDEX of a system-memory buffer; 0, said, for another buffer or an index past it */
uint32_t CTIL_N(host_hsa_read32)(uint32_t buffer, uint32_t index);
void CTIL_N(host_hsa_write32)(uint32_t buffer, uint32_t index, uint32_t v);
/* BYTES from buffer SRC's start to DST's, by the runtime -> 0; -1 refused */
int32_t CTIL_N(host_hsa_copy)(uint32_t dst, uint32_t src, uint32_t bytes);
/* KERNEL on INVOCATIONS invocations, WORKGROUP a workgroup (1-dimensional), its arguments the addresses of
 * the buffers B0, B1, B2 (0: a null pointer), waited for -> 0 it ran to its end; -1 it could not, or it has
 * not ended in CTIL_HSA_WAIT_SECONDS */
int32_t CTIL_N(host_hsa_dispatch)(uint32_t kernel, uint32_t invocations, uint32_t workgroup, uint32_t b0,
				  uint32_t b1, uint32_t b2);
/* the last dispatch's time on the GPU, from its start to its end (the runtime's profiling), in nanoseconds */
uint64_t CTIL_N(host_hsa_dispatch_ns)(void);
void CTIL_N(host_hsa_close)(void);

#define CTIL_HSA_WAIT_SECONDS 10

/* for C beside the generated code (tests/isel/hsarun.c): why the runtime is not open; a system-memory
 * buffer's address (NULL for another) */
const char *CTIL_N(hsa_why)(void);
void *CTIL_N(hsa_pointer)(uint32_t buffer);

#endif
