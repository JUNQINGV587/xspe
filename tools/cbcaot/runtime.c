/* runtime.c - the C side of a C bitcode program's ahead-of-time runtime (tools/cbcaot/runtime.lisp).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The object cbcaot wrote (src/rec/aot.lisp) holds the image's words, a descriptor of it, the blocks, a
 * 32-bit word per code word naming the block that starts there, and a thunk per exported function. Here
 * the words are mapped at their base (the native memory mode: an address of the bitcode is the host's),
 * a block is found and run (a function (state, membase), membase 0 as the wide space's base is), each host
 * thread gets a slot (a state of runtime.lisp's), and a thunk's call runs its function there. */
#include <errno.h>
#include <inttypes.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include "runtime.h"

/* the object's (aot.lisp, aot-run) */
extern const uint8_t cbc_aot_image[];
extern const uint64_t cbc_aot_desc[8]; /* base, entry, words, code words, zeroed bytes, TLS size, init, init size */
extern const uint32_t cbc_aot_table[];
extern const uint8_t cbc_aot_text[];

/* runtime.lisp's entry for a thunk */
uint64_t CTIL_N(aot_call)(uint32_t slot, uint64_t pc, uint64_t sig, uint64_t regs, uint64_t fault);

#define CBC_AOT_THREADS 256u /* runtime.lisp's +aot-threads+ */

static pthread_once_t load_once = PTHREAD_ONCE_INIT;
static int32_t load_status = -1;

static void load(void)
{
	uint64_t base = cbc_aot_desc[0], words = cbc_aot_desc[2], bss = cbc_aot_desc[4];
	uint64_t page = 4096, size = (8 * words + bss + page - 1) & ~(page - 1);
	void *want = (void *)(uintptr_t)base, *m;
	int flags = MAP_PRIVATE | MAP_ANON;

#if defined(MAP_FIXED_NOREPLACE)
	flags |= MAP_FIXED_NOREPLACE;
#elif defined(MAP_EXCL)
	flags |= MAP_FIXED | MAP_EXCL;
#endif
	m = mmap(want, (size_t)size, PROT_READ | PROT_WRITE, flags, -1, 0);
	if (m != want) {
		fprintf(stderr, "cbcaot: the image's 0x%" PRIx64 " bytes at its base 0x%" PRIx64 " do not map there: %s\n",
			size, base, m == MAP_FAILED ? strerror(errno) : "the host gave another address");
		if (m != MAP_FAILED)
			munmap(m, (size_t)size);
		return;
	}
	memcpy(m, cbc_aot_image, (size_t)(8 * words));
	load_status = 0;
}

int32_t CTIL_N(host_aot_load)(void)
{
	pthread_once(&load_once, load);
	return load_status;
}

uint64_t CTIL_N(host_aot_desc)(uint32_t i) { return i < 8 ? cbc_aot_desc[i] : 0; }

uint32_t CTIL_N(host_aot_block)(uint64_t pc)
{
	uint64_t at = pc - cbc_aot_desc[0];

	return pc >= cbc_aot_desc[0] && at / 8 < cbc_aot_desc[3] && (at & 7) == 0 ? cbc_aot_table[at / 8] : 0;
}

uint32_t CTIL_N(host_aot_run)(uint32_t off, void *cpu)
{
	uint32_t (*fn)(void *, uint8_t *);
	const uint8_t *p = cbc_aot_text + off;

	memcpy(&fn, &p, sizeof fn);
	return fn(cpu, NULL);
}

uint64_t CTIL_N(host_aot_map)(uint64_t n)
{
	void *m = mmap(NULL, (size_t)n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);

	return m == MAP_FAILED ? 0 : (uint64_t)(uintptr_t)m;
}

static uint32_t slots;
static __thread uint32_t slot_1; /* this thread's slot + 1, 0 before its first ask */

uint32_t CTIL_N(host_aot_slot)(void)
{
	if (slot_1 == 0) {
		uint32_t s = __atomic_fetch_add(&slots, 1u, __ATOMIC_RELAXED);

		if (s >= CBC_AOT_THREADS) {
			fprintf(stderr, "cbcaot: host thread %" PRIu32 " runs bitcode: the runtime has states for %u\n", s + 1,
				CBC_AOT_THREADS);
			return s;
		}
		slot_1 = s + 1;
	}
	return slot_1 - 1;
}

/* a thunk's call (aot.lisp writes the thunk): DESC the function's address in the image, then its signature;
 * REGS rdi to r9, then xmm0 to xmm7, as the thunk saved them -> r0, which the thunk gives as rax and xmm0. A
 * run that ends otherwise than by the function's return was said: the process ends with status 3 */
uint64_t cbc_aot_call(const uint8_t *desc, const uint64_t *regs)
{
	uint64_t pc, r, fault = 0;
	uint32_t slot;

	if (CTIL_N(host_aot_load)() != 0)
		exit(2);
	slot = CTIL_N(host_aot_slot)();
	if (slot >= CBC_AOT_THREADS)
		exit(3);
	memcpy(&pc, desc, 8);
	r = CTIL_N(aot_call)(slot, pc, (uint64_t)(uintptr_t)(desc + 8), (uint64_t)(uintptr_t)regs,
			     (uint64_t)(uintptr_t)&fault);
	if (fault)
		exit(3);
	return r;
}
