/* runtime.h - runtime.c's host functions, for the C that ctil writes from runtime.lisp (force-included).
 * SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef CBCAOT_RUNTIME_H
#define CBCAOT_RUNTIME_H
#include <stdint.h>
#include "ctilrt.h"

/* the image's words at their base and the zeroed bytes after them, once -> 0, or -1 after saying why */
int32_t CTIL_N(host_aot_load)(void);
/* word I of the image's descriptor: base, entry, words, code words, zeroed bytes, TLS size, init, init size */
uint64_t CTIL_N(host_aot_desc)(uint32_t i);
/* the offset in the blocks + 1 of the one that starts at PC, 0 where none does */
uint32_t CTIL_N(host_aot_block)(uint64_t pc);
/* the block at OFF run on the state CPU -> the instructions it ran */
uint32_t CTIL_N(host_aot_run)(uint32_t off, void *cpu);
/* N bytes of fresh pages, which the system gives memory when touched -> their address, or 0 */
uint64_t CTIL_N(host_aot_map)(uint64_t n);
/* this host thread's slot, a state of runtime.lisp's, given at its first ask (CBC_AOT_THREADS of them) */
uint32_t CTIL_N(host_aot_slot)(void);
#endif
