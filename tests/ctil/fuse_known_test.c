/* fuse_known_test.c - standalone C unit & exhaustive soundness tests for
 * ctil_fg_known_bits and ctil_fg_block_contracts (tools/ctil/src/fuse.c).
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "fuse.h"

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int failures = 0;

static void check_eq_u64(const char *tag, uint64_t got, uint64_t want)
{
	if (got != want) {
		fprintf(stderr, "FAIL %s: got=0x%llx want=0x%llx\n",
		        tag, (unsigned long long)got, (unsigned long long)want);
		failures++;
	}
}

static void check_eq_i64(const char *tag, int64_t got, int64_t want)
{
	if (got != want) {
		fprintf(stderr, "FAIL %s: got=%lld want=%lld\n",
		        tag, (long long)got, (long long)want);
		failures++;
	}
}

static void set_node(struct ctil_fgraph *g, int i, uint8_t op, int a0, int a1, int a2,
                     int64_t kv, uint8_t pin, int wrap_w)
{
	g->op[i] = op;
	g->isk[i] = (op == FOP_CONST) ? 1 : 0;
	g->arg[i][0] = a0;
	g->arg[i][1] = a1;
	g->arg[i][2] = a2;
	g->kv[i] = kv;
	g->pinned[i] = pin;
	g->wrap_w[i] = wrap_w;
	if (a0 >= 0 && a0 < i) g->uses[a0]++;
	if (a1 >= 0 && a1 < i) g->uses[a1]++;
	if (a2 >= 0 && a2 < i) g->uses[a2]++;
}

/* Exhaustively check soundness of known0/known1 over all 256x256 8-bit inputs
 * matching (k0a, k1a) and (k0b, k1b) for binary ops. */
static void test_exhaustive_8bit(void)
{
	const uint8_t ops[] = { FOP_ADD, FOP_SUB, FOP_MUL, FOP_AND, FOP_OR, FOP_XOR };
	const uint64_t masks[][4] = {
		/* k0a, k1a, k0b, k1b */
		{ 0x03, 0x00, 0x03, 0x00 },
		{ 0xF0, 0x01, 0xF0, 0x01 },
		{ 0xAA, 0x50, 0x55, 0x02 },
		{ 0xE0, 0x00, 0xE0, 0x00 },
		{ 0x0F, 0x10, 0x01, 0x00 }
	};
	int oi, mi;

	for (oi = 0; oi < (int)(sizeof(ops) / sizeof(ops[0])); oi++) {
		for (mi = 0; mi < (int)(sizeof(masks) / sizeof(masks[0])); mi++) {
			struct ctil_fgraph g;
			int w[3] = { 8, 8, 8 };
			uint64_t ik0[3] = { masks[mi][0], masks[mi][2], 0 };
			uint64_t ik1[3] = { masks[mi][1], masks[mi][3], 0 };
			uint64_t rk0, rk1;
			unsigned a, b;

			ctil_fg_init(&g, 3);
			set_node(&g, 0, FOP_VAR, -1, -1, -1, 0, 0, 0);
			set_node(&g, 1, FOP_VAR, -1, -1, -1, 0, 0, 0);
			set_node(&g, 2, ops[oi], 0, 1, -1, 0, 1, 0);
			ctil_fg_known_bits(&g, w, ik0, ik1);
			rk0 = g.known0[2];
			rk1 = g.known1[2];
			check_eq_u64("disjoint_k0_k1", rk0 & rk1, 0ULL);

			for (a = 0; a < 256u; a++) {
				if ((a & ik0[0]) != 0u || (a & ik1[0]) != ik1[0])
					continue;
				for (b = 0; b < 256u; b++) {
					uint8_t r = 0;
					if ((b & ik0[1]) != 0u || (b & ik1[1]) != ik1[1])
						continue;
					switch (ops[oi]) {
					case FOP_ADD: r = (uint8_t)(a + b); break;
					case FOP_SUB: r = (uint8_t)(a - b); break;
					case FOP_MUL: r = (uint8_t)(a * b); break;
					case FOP_AND: r = (uint8_t)(a & b); break;
					case FOP_OR:  r = (uint8_t)(a | b); break;
					case FOP_XOR: r = (uint8_t)(a ^ b); break;
					default: break;
					}
					if ((r & rk0) != 0u || (r & rk1) != rk1) {
						fprintf(stderr, "FAIL sound op=%u mi=%d a=%u b=%u r=0x%x k0=0x%llx k1=0x%llx\n",
						        ops[oi], mi, a, b, r,
						        (unsigned long long)rk0, (unsigned long long)rk1);
						failures++;
						ctil_fg_free(&g);
						return;
					}
				}
			}
			ctil_fg_free(&g);
		}
	}
}

static void test_unary_shifts_add_mul(void)
{
	struct ctil_fgraph g;
	int w[10] = { 32, 32, 32, 32, 32, 32, 32, 32, 32, 32 };

	/* 0: var x
	 * 1: const 2
	 * 2: shl(x, 2)        -> low 2 bits known 0
	 * 3: const 4
	 * 4: add(shl(x,2), 4) -> low 2 bits still known 0
	 * 5: neg(add(...))    -> low 2 bits still known 0
	 * 6: const 3
	 * 7: and(x, 3)        -> bits 2..31 known 0
	 * 8: add(n7, n7)      -> bits 3..31 known 0, bit 0 known 0 (max 6)
	 * 9: mul(n2, n2)      -> low 4 bits known 0
	 */
	ctil_fg_init(&g, 10);
	set_node(&g, 0, FOP_VAR,   -1, -1, -1, 0, 0, 0);
	set_node(&g, 1, FOP_CONST, -1, -1, -1, 2, 0, 0);
	set_node(&g, 2, FOP_SHL,    0,  1, -1, 0, 0, 0);
	set_node(&g, 3, FOP_CONST, -1, -1, -1, 4, 0, 0);
	set_node(&g, 4, FOP_ADD,    2,  3, -1, 0, 0, 0);
	set_node(&g, 5, FOP_NEG,    4, -1, -1, 0, 1, 0);
	set_node(&g, 6, FOP_CONST, -1, -1, -1, 3, 0, 0);
	set_node(&g, 7, FOP_AND,    0,  6, -1, 0, 0, 0);
	set_node(&g, 8, FOP_ADD,    7,  7, -1, 0, 1, 0);
	set_node(&g, 9, FOP_MUL,    2,  2, -1, 0, 1, 0);

	ctil_fg_known_bits(&g, w, NULL, NULL);

	check_eq_u64("shl2_k0", g.known0[2], 0x3ULL);
	check_eq_u64("add4_k0", g.known0[4], 0x3ULL);
	check_eq_u64("neg_k0",  g.known0[5], 0x3ULL);
	check_eq_u64("and3_k0", g.known0[7], 0xFFFFFFFCULL);
	check_eq_u64("add_and3_k0", g.known0[8], 0xFFFFFFF8ULL);
	check_eq_u64("mul_tz_k0", g.known0[9], 0xFULL);

	ctil_fg_free(&g);
}

static void test_block_contracts_and_ranges(void)
{
	struct ctil_fgraph g;
	int w[8] = { 16, 16, 16, 16, 16, 16, 16, 16 };
	int64_t tlo[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
	int64_t thi[8] = { 15, 255, 65535, 65535, 65535, 65535, 65535, 65535 };
	uint64_t ik0[8] = { 0, 0xFFF8ULL, 0, 0, 0, 0, 0, 0 };
	uint64_t ik1[8] = { 0, 0x0001ULL, 0, 0, 0, 0, 0, 0 };
	/* root 5 demands low 8 bits (0xFF); root 7 is a dead flag (0) */
	uint64_t rdem[8] = { 0, 0, 0, 0, 0, 0xFFULL, 0, 0ULL };

	/* 0: var x in [0, 15] -> range proves k0 >= 0xFFF0
	 * 1: var y in [0, 255] with ik0=0xFFF8, ik1=1 -> known tightens range to [1, 7]
	 * 2: const 0x0F
	 * 3: and(x, 0x0F)
	 * 4: and(y, 0x0F)
	 * 5: and(n3, n4)  [pinned root 0, root_dem = 0xFF]
	 * 6: xor(x, y)    [only used by dead flag root 7]
	 * 7: or(n6, n2)   [pinned root 1, root_dem = 0 (dead flag)]
	 */
	ctil_fg_init(&g, 8);
	set_node(&g, 0, FOP_VAR,   -1, -1, -1, 0, 0, 0);
	set_node(&g, 1, FOP_VAR,   -1, -1, -1, 0, 0, 0);
	set_node(&g, 2, FOP_CONST, -1, -1, -1, 0x0F, 0, 0);
	set_node(&g, 3, FOP_AND,    0,  2, -1, 0, 0, 0);
	set_node(&g, 4, FOP_AND,    1,  2, -1, 0, 0, 0);
	set_node(&g, 5, FOP_AND,    3,  4, -1, 0, 1, 0);
	set_node(&g, 6, FOP_XOR,    0,  1, -1, 0, 0, 0);
	set_node(&g, 7, FOP_OR,     6,  2, -1, 0, 1, 0);

	ctil_fg_block_contracts(&g, w, tlo, thi, ik0, ik1, rdem);

	/* Range [0, 15] proves bits 4..15 are 0 on node 0 */
	check_eq_u64("range_to_k0", g.known0[0], 0xFFF0ULL);
	/* Known bits on node 1 tighten [0, 255] -> [1, 7] */
	check_eq_i64("kbits_to_lo", g.lo[1], 1);
	check_eq_i64("kbits_to_hi", g.hi[1], 7);
	/* Dead flag root 7 demands nothing from node 6 */
	check_eq_u64("dead_root_dem7", g.dem[7], 0ULL);
	check_eq_u64("dead_root_dem6", g.dem[6], 0ULL);
	/* Asymmetric AND on node 5 (n3 & n4, both k0 >= 0xFFF0, n4 has k0=0xFFF8):
	 * n3 only needs bits not zeroed by n4 (0xFF & 0x07 = 0x07),
	 * while n4 keeps bits needed to preserve the shared zeroing (0xFF). */
	check_eq_u64("asym_and_dem3", g.dem[3], 0x07ULL);
	check_eq_u64("asym_and_dem4", g.dem[4], 0xFFULL);

	ctil_fg_free(&g);
}

static void test_sel_known_cond(void)
{
	struct ctil_fgraph g;
	int w[4] = { 8, 8, 8, 8 };
	uint64_t ik0[4] = { 0xFFULL, 0x00ULL, 0xF0ULL, 0ULL };
	uint64_t ik1[4] = { 0x00ULL, 0x01ULL, 0x02ULL, 0ULL };
	uint64_t rdem[4] = { 0, 0, 0, 0xFFULL };

	/* 0: cond (known 0) -> SEL selects c (node 2), b (node 1) gets dem == 0 */
	ctil_fg_init(&g, 4);
	set_node(&g, 0, FOP_VAR, -1, -1, -1, 0, 0, 0);
	set_node(&g, 1, FOP_VAR, -1, -1, -1, 0, 0, 0);
	set_node(&g, 2, FOP_VAR, -1, -1, -1, 0, 0, 0);
	set_node(&g, 3, FOP_SEL,  0,  1,  2, 0, 1, 0);

	ctil_fg_block_contracts(&g, w, NULL, NULL, ik0, ik1, rdem);
	check_eq_u64("sel_k0", g.known0[3], 0xF0ULL);
	check_eq_u64("sel_k1", g.known1[3], 0x02ULL);
	check_eq_u64("sel_dead_branch_b", g.dem[1], 0ULL);
	check_eq_u64("sel_live_branch_c", g.dem[2], 0xFFULL);

	ctil_fg_free(&g);
}

int main(void)
{
	test_exhaustive_8bit();
	test_unary_shifts_add_mul();
	test_block_contracts_and_ranges();
	test_sel_known_cond();
	if (failures) {
		fprintf(stderr, "ctil_fuse_known_test: %d failures\n", failures);
		return 1;
	}
	printf("ctil_fuse_known_test: all checks passed\n");
	return 0;
}
