/* region_test.c - the disjoint-region queries (tools/ctil/src/region.c)
 * against every input that their facts allow.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Part 1: random regions in spaces of 2^3 to 2^6 bytes. For each pair, every
 * start that the facts allow is tried (and, for one base, every value of the
 * base): a DISJOINT pair must have no byte in common at each of them, an
 * OVERLAP pair one byte or more at each of them. The delta and the contains
 * answers are checked the same way.
 * Part 2: the cases that each test must decide, also at 64 bits.
 */
#include "region.h"

#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(c, ...)                                   \
	do {                                                \
		if (!(c)) {                                     \
			failures++;                                 \
			printf("FAIL %s:%d: ", __FILE__, __LINE__); \
			printf(__VA_ARGS__);                        \
			printf("\n");                               \
		}                                               \
	} while (0)

static uint64_t rng_state = 0x2026120700000001ULL;

static uint64_t rnd(void)
{
	rng_state = rng_state * 6364136223846793005ULL + 1442695040888963407ULL;
	return rng_state >> 17;
}

/* START satisfies the facts of R (mod M = MASK + 1) */
static int start_ok(const struct ctil_region *r, uint64_t s, uint64_t mask)
{
	if ((s & r->k0 & mask) != 0 || (s & r->k1 & mask) != (r->k1 & mask))
		return 0;
	if (r->ranged && ((s - r->lo) & mask) > (r->span > mask ? mask : r->span))
		return 0;
	return 1;
}

static int bytes_meet(uint64_t sa, uint64_t na, uint64_t sb, uint64_t nb, uint64_t mask)
{
	uint64_t i, j;

	for (i = 0; i < na; i++)
		for (j = 0; j < nb; j++)
			if (((sa + i) & mask) == ((sb + j) & mask))
				return 1;
	return 0;
}

static void random_region(struct ctil_region *r, int bits, uint64_t mask)
{
	uint64_t pick = rnd() % 8;

	memset(r, 0, sizeof *r);
	r->base = (int32_t)(rnd() % 3) - 1;
	r->off = rnd() & mask;
	r->size = pick == 0 ? 0 : pick < 6 ? 1 + rnd() % 4 : rnd() % (mask + 3);
	/* known bits: a random subset, low bits more often (an alignment) */
	if (rnd() % 2) {
		uint64_t known = rnd() & mask;
		if (rnd() % 2)
			known |= (1ULL << (rnd() % bits)) - 1;
		r->k1 = rnd() & known;
		r->k0 = known & ~r->k1;
	}
	if (rnd() % 2) {
		r->ranged = 1;
		r->lo = rnd() & mask;
		r->span = rnd() % (mask + 1);
	}
}

struct answer {
	int kind, why, hasd, cont;
	uint64_t d;
};

/* the answers against the bytes at starts SA and SB */
static void check_starts(const struct ctil_region *a, const struct ctil_region *b, int bits,
                         const struct answer *ans, uint64_t sa, uint64_t sb)
{
	uint64_t mask = (1ULL << bits) - 1, i;
	int meet = bytes_meet(sa, a->size, sb, b->size, mask), inside = a->size != 0;

	for (i = 0; i < b->size && i <= mask; i++)
		if (((sb + i - sa) & mask) >= a->size && a->size <= mask)
			inside = 0;
	if (b->size == 0)
		inside = 1;
	CHECK(ans->kind != CTIL_ALIAS_DISJOINT || !meet,
	      "bits %d: DISJOINT (why %d) but starts %llu+%llu and %llu+%llu meet", bits, ans->why,
	      (unsigned long long)sa, (unsigned long long)a->size, (unsigned long long)sb,
	      (unsigned long long)b->size);
	CHECK(ans->kind != CTIL_ALIAS_OVERLAP || meet,
	      "bits %d: OVERLAP (why %d) but starts %llu+%llu and %llu+%llu do not meet", bits, ans->why,
	      (unsigned long long)sa, (unsigned long long)a->size, (unsigned long long)sb,
	      (unsigned long long)b->size);
	CHECK(!ans->hasd || ((sb - sa) & mask) == ans->d, "bits %d: delta %llu, but %llu - %llu", bits,
	      (unsigned long long)ans->d, (unsigned long long)sb, (unsigned long long)sa);
	CHECK(!ans->cont || inside, "bits %d: contains, but %llu+%llu is not inside %llu+%llu", bits,
	      (unsigned long long)sb, (unsigned long long)b->size, (unsigned long long)sa,
	      (unsigned long long)a->size);
}

static void part1(void)
{
	long count[3] = {0, 0, 0}, deltas = 0, contains = 0, all = 0;
	int iter, bits;

	for (bits = 3; bits <= 6; bits++) {
		uint64_t mask = (1ULL << bits) - 1;
		for (iter = 0; iter < 40000 && failures < 20; iter++) {
			struct ctil_region a, b;
			struct answer ans;
			uint64_t v, sa, sb;

			random_region(&a, bits, mask);
			random_region(&b, bits, mask);
			if (rnd() % 3 == 0)
				b.base = a.base;
			ans.kind = ctil_region_alias(&a, &b, bits, &ans.why);
			ans.d = 0;
			ans.hasd = ctil_region_delta(&a, &b, bits, &ans.d);
			ans.cont = ctil_region_contains(&a, &b, bits);
			count[ans.kind]++;
			deltas += ans.hasd;
			contains += ans.cont;
			all++;
			if (a.base >= 0 && a.base == b.base) {
				/* one base: every value of it that both facts allow */
				for (v = 0; v <= mask; v++) {
					sa = (v + a.off) & mask;
					sb = (v + b.off) & mask;
					if (start_ok(&a, sa, mask) && start_ok(&b, sb, mask))
						check_starts(&a, &b, bits, &ans, sa, sb);
				}
				continue;
			}
			for (sa = 0; sa <= mask; sa++)
				for (sb = 0; sb <= mask; sb++)
					if (start_ok(&a, sa, mask) && start_ok(&b, sb, mask))
						check_starts(&a, &b, bits, &ans, sa, sb);
		}
	}
	printf("part 1: %ld pairs: %ld disjoint, %ld overlap, %ld unknown; %ld deltas, %ld contains\n",
	       all, count[CTIL_ALIAS_DISJOINT], count[CTIL_ALIAS_OVERLAP], count[CTIL_ALIAS_UNKNOWN],
	       deltas, contains);
}

static struct ctil_region reg(int base, uint64_t off, uint64_t size)
{
	struct ctil_region r;

	memset(&r, 0, sizeof r);
	r.base = base;
	r.off = off;
	r.size = size;
	return r;
}

static void expect(const struct ctil_region *a, const struct ctil_region *b, int bits,
                   int kind, int why, const char *name)
{
	int w, k = ctil_region_alias(a, b, bits, &w);

	CHECK(k == kind && w == why, "%s: kind %d why %d, want %d %d", name, k, w, kind, why);
	k = ctil_region_alias(b, a, bits, &w);
	CHECK(k == kind && w == why, "%s (swapped): kind %d why %d, want %d %d", name, k, w, kind, why);
}

static void part2(void)
{
	struct ctil_region a, b, r[3];
	uint64_t d;
	int i, j;

	/* two words at r1 + 0 and r1 + 4: disjoint, adjacent */
	a = reg(0, 0, 4);
	b = reg(0, 4, 4);
	expect(&a, &b, 32, CTIL_ALIAS_DISJOINT, CTIL_WHY_BASE, "base adjacent");
	CHECK(ctil_region_delta(&a, &b, 32, &d) && d == 4, "base delta %llu", (unsigned long long)d);
	b = reg(0, 2, 4);
	expect(&a, &b, 32, CTIL_ALIAS_OVERLAP, CTIL_WHY_BASE, "base overlap");
	/* around the end of the space: r1 - 4 and r1 */
	a = reg(0, 0xfffffffcULL, 4);
	b = reg(0, 0, 4);
	expect(&a, &b, 32, CTIL_ALIAS_DISJOINT, CTIL_WHY_BASE, "base wrap");
	a.size = 5;
	expect(&a, &b, 32, CTIL_ALIAS_OVERLAP, CTIL_WHY_BASE, "base wrap overlap");
	a = reg(0, ~0ULL - 7, 8);
	b = reg(0, 0, 8);
	expect(&a, &b, 64, CTIL_ALIAS_DISJOINT, CTIL_WHY_BASE, "base wrap 64");
	/* empty and full */
	a = reg(-1, 0, 0);
	b = reg(-1, 0, 8);
	expect(&a, &b, 64, CTIL_ALIAS_DISJOINT, CTIL_WHY_EMPTY, "empty");
	a = reg(-1, 0, 200);
	b = reg(-1, 0, 100);
	expect(&a, &b, 8, CTIL_ALIAS_OVERLAP, CTIL_WHY_FULL, "full");
	/* two constants */
	a = reg(-1, 0, 4);
	a.k1 = 0x1000;
	a.k0 = ~0x1000ULL;
	b = a;
	b.k1 = 0x1004;
	b.k0 = ~0x1004ULL;
	expect(&a, &b, 64, CTIL_ALIAS_DISJOINT, CTIL_WHY_CONST, "const");
	CHECK(ctil_region_delta(&a, &b, 64, &d) && d == 4, "const delta");
	b.k1 = 0x1002;
	b.k0 = ~0x1002ULL;
	expect(&a, &b, 64, CTIL_ALIAS_OVERLAP, CTIL_WHY_CONST, "const overlap");
	/* ranges: an index below 256, and one at 256 or above */
	a = reg(0, 0, 4);
	a.ranged = 1;
	a.lo = 0;
	a.span = 252;
	b = reg(1, 0, 4);
	b.ranged = 1;
	b.lo = 256;
	b.span = 1000;
	expect(&a, &b, 32, CTIL_ALIAS_DISJOINT, CTIL_WHY_RANGE, "range");
	b.lo = 254;
	expect(&a, &b, 32, CTIL_ALIAS_UNKNOWN, CTIL_WHY_NONE, "range meets");
	/* a range that wraps: 0xfffffff0 .. 0x0000000f, and 0x100 */
	a.lo = 0xfffffff0ULL;
	a.span = 0x1f;
	b.lo = 0x100;
	b.span = 0;
	expect(&a, &b, 32, CTIL_ALIAS_DISJOINT, CTIL_WHY_RANGE, "range wraps");
	/* the high bits from the known bits: one in 0x1000xxxx, one in 0x2000xxxx */
	a = reg(0, 0, 8);
	a.k1 = 0x10000000;
	a.k0 = 0xef000000;
	b = reg(1, 0, 8);
	b.k1 = 0x20000000;
	b.k0 = 0xdf000000;
	expect(&a, &b, 32, CTIL_ALIAS_DISJOINT, CTIL_WHY_RANGE, "known high bits");
	/* alignment: two 16-byte slots, one at 0 mod 16, the other at 8 mod 16 */
	a = reg(0, 0, 8);
	a.k0 = 0xf;
	b = reg(1, 0, 8);
	b.k0 = 0x7;
	b.k1 = 0x8;
	expect(&a, &b, 64, CTIL_ALIAS_DISJOINT, CTIL_WHY_ALIGN, "align");
	b.size = 9;
	expect(&a, &b, 64, CTIL_ALIAS_UNKNOWN, CTIL_WHY_NONE, "align too big");
	/* contains: a word inside a doubleword, and not past its end */
	a = reg(0, 0, 8);
	b = reg(0, 4, 4);
	CHECK(ctil_region_contains(&a, &b, 32), "contains");
	b.off = 5;
	CHECK(!ctil_region_contains(&a, &b, 32), "not contains");
	b = reg(1, 4, 4);
	CHECK(!ctil_region_contains(&a, &b, 32), "contains with no delta");
	/* all disjoint, and the first pair that is not */
	r[0] = reg(0, 0, 4);
	r[1] = reg(0, 4, 4);
	r[2] = reg(0, 8, 4);
	CHECK(ctil_region_all_disjoint(r, 3, 32, &i, &j), "all disjoint");
	r[2].off = 6;
	CHECK(!ctil_region_all_disjoint(r, 3, 32, &i, &j) && i == 1 && j == 2, "first pair %d %d", i, j);
	/* bad widths give no answer */
	CHECK(ctil_region_alias(&r[0], &r[1], 0, NULL) == CTIL_ALIAS_UNKNOWN, "bits 0");
	CHECK(ctil_region_alias(&r[0], &r[1], 65, NULL) == CTIL_ALIAS_UNKNOWN, "bits 65");
	printf("part 2: done\n");
}

int main(void)
{
	part1();
	part2();
	if (failures) {
		printf("%d failures\n", failures);
		return 1;
	}
	printf("ok\n");
	return 0;
}
