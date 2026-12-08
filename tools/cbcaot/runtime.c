/* runtime.c - the C side of a C bitcode program's ahead-of-time runtime (tools/cbcaot/runtime.lisp).
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The object cbcaot wrote (src/rec/aot.lisp) holds the image's words, a descriptor of it, the blocks and a
 * 32-bit word per code word naming the block that starts there. Here the words are mapped at their base
 * (the native memory mode: an address of the bitcode is the host's), and a block is found and run: a
 * function (state, membase), membase 0 as the wide space's base is. */
#include <errno.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include "ctilrt.h"

/* the object's (aot.lisp, aot-run) */
extern const uint8_t cbc_aot_image[];
extern const uint64_t cbc_aot_desc[8]; /* base, entry, words, code words, zeroed bytes, TLS size, init, init size */
extern const uint32_t cbc_aot_table[];
extern const uint8_t cbc_aot_text[];

int32_t CTIL_N(host_aot_load)(void)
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
		return -1;
	}
	memcpy(m, cbc_aot_image, (size_t)(8 * words));
	return 0;
}

uint64_t CTIL_N(host_aot_desc)(uint32_t i) { return i < 8 ? cbc_aot_desc[i] : 0; }

/* the offset in the blocks + 1 of the one at PC, 0 where none starts */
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
