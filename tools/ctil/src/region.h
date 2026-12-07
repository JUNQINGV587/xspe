/* region.h - disjoint-region and non-alias queries over guest memory.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * A region is the SIZE bytes at START, START + 1, ... START + SIZE - 1 of an
 * address space of 2^bits bytes (1 <= bits <= 64): every address wraps at
 * 2^bits. START is BASE + OFF, where BASE is a symbolic value (two regions
 * with the same BASE id share it) and OFF a constant. The facts on START are
 * its known bits (k0: bits proved 0, k1: bits proved 1) and an arc of the
 * ring that holds it: START is one of LO, LO + 1, ... LO + SPAN (mod 2^bits).
 *
 * The queries are light: no SAT. They use only these tests, in this order:
 *  - an empty region overlaps nothing; two regions that hold more than
 *    2^bits bytes together overlap;
 *  - the same BASE: the offsets decide it exactly (DISJOINT or OVERLAP);
 *  - two constant starts: exact;
 *  - the arcs of the starts, widened by the sizes, do not meet (RANGE);
 *  - the low K bits of both starts are known, and the two regions do not
 *    meet modulo 2^K (ALIGN): equal addresses have equal low bits.
 * Each answer DISJOINT or OVERLAP holds for every value of the bases that
 * the facts allow. UNKNOWN is no answer: the caller can ask the prover.
 *
 * Compile with -DCTIL_REGION_STANDALONE to link without the ctil Lisp runtime.
 */
#ifndef CTIL_REGION_H
#define CTIL_REGION_H

#include <stdint.h>

enum ctil_alias_kind {
	CTIL_ALIAS_UNKNOWN = 0,  /* not decided by the light tests */
	CTIL_ALIAS_DISJOINT = 1, /* no byte in common, for every input */
	CTIL_ALIAS_OVERLAP = 2   /* one byte or more in common, for every input */
};

enum ctil_alias_why {
	CTIL_WHY_NONE = 0,
	CTIL_WHY_EMPTY,  /* a region of no bytes */
	CTIL_WHY_FULL,   /* the two sizes together are more than the space */
	CTIL_WHY_BASE,   /* the same symbolic base: the offsets decide */
	CTIL_WHY_CONST,  /* two constant starts */
	CTIL_WHY_RANGE,  /* the arcs of the starts do not meet */
	CTIL_WHY_ALIGN   /* the known low bits of the starts do not meet */
};

struct ctil_region {
	int32_t base;    /* symbolic base id; -1: no base (only the facts) */
	uint64_t off;    /* START = BASE + OFF (mod 2^bits) */
	uint64_t size;   /* bytes; 0 is empty; more than 2^bits is all the space */
	uint64_t k0;     /* bits of START proved 0 */
	uint64_t k1;     /* bits of START proved 1 */
	uint8_t ranged;  /* 1: START is in the arc LO .. LO + SPAN */
	uint64_t lo;
	uint64_t span;
};

/* Is A disjoint from B? -> enum ctil_alias_kind; *why (may be NULL) gets
 * the enum ctil_alias_why of the answer. */
int ctil_region_alias(const struct ctil_region *a, const struct ctil_region *b,
                      int bits, int *why);

/* START(B) - START(A) mod 2^bits when it is one constant for every input
 * (the same base, or two constant starts): 1 and *d, else 0. */
int ctil_region_delta(const struct ctil_region *a, const struct ctil_region *b,
                      int bits, uint64_t *d);

/* 1 when each byte of B is a byte of A for every input, else 0. */
int ctil_region_contains(const struct ctil_region *a, const struct ctil_region *b,
                         int bits);

/* 1 when the N regions are pairwise DISJOINT. Else 0, and *ia < *ib (may be
 * NULL) name the first pair that is not proved. */
int ctil_region_all_disjoint(const struct ctil_region *r, int n, int bits,
                             int *ia, int *ib);

#ifndef CTIL_REGION_STANDALONE
void region_init(void);
#endif

#endif
