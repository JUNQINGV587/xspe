/* SPDX-License-Identifier: GPL-3.0-or-later */
/* GCC's __atomic built-ins as the bitcode's atomic instructions, a word a
 * line: a load is ld relaxed and lda above; a store st, stl, or stl then
 * fence; exchange, fetch-and-op and compare-and-exchange are amo* and cas;
 * nand is a cas loop; a fence is fence above relaxed. Thread-local objects
 * are at the thread pointer, r252: tdata (an initialiser) then tbss. */
#include <stdint.h>

static _Thread_local uint32_t zeroed;
__thread uint64_t counted = 7;

uint64_t
load(uint64_t *p, uint8_t *b)
{
	return __atomic_load_n(p, __ATOMIC_RELAXED) + __atomic_load_n(b, __ATOMIC_ACQUIRE);
}

void
store(uint32_t *p, uint16_t v)
{
	__atomic_store_n(p, v, __ATOMIC_RELAXED);
	__atomic_store_n(p, 1, __ATOMIC_RELEASE);
	__atomic_store_n(&zeroed, 2, __ATOMIC_SEQ_CST);
}

int
rmw(uint64_t *p, uint64_t *expected)
{
	uint64_t old = __atomic_exchange_n(p, 5, __ATOMIC_SEQ_CST);

	old += __atomic_fetch_add(p, 1, __ATOMIC_SEQ_CST) + __atomic_sub_fetch(p, 2, __ATOMIC_ACQ_REL);
	old ^= __atomic_fetch_nand(&counted, old, __ATOMIC_RELAXED);
	__atomic_thread_fence(__ATOMIC_ACQUIRE);
	__atomic_thread_fence(__ATOMIC_RELAXED);
	return __atomic_compare_exchange_n(p, expected, old, 0, __ATOMIC_SEQ_CST, __ATOMIC_RELAXED);
}
