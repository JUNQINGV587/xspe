/* region.c - disjoint-region and non-alias queries over guest memory.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The tests are the ones region.h lists. Each works on arcs of the ring of
 * 2^bits addresses: the arc (s, l) is the l + 1 addresses s, s + 1, ...
 * s + l (mod 2^bits), with l <= mask. Two arcs meet if and only if one holds
 * the start of the other: walk back from a common address in each arc, and
 * the start that comes first is in the other arc.
 */
#include "region.h"

#include <stddef.h>

#ifndef CTIL_REGION_STANDALONE
#include "lisp.h"

#define A0 car(args)
#define A1 car(cdr(args))
#define A2 car(cdr(cdr(args)))
#define DEF(name) static L name(L args, L form)
#endif

static uint64_t region_mask(int bits)
{
	return bits >= 64 ? ~0ULL : (1ULL << bits) - 1;
}

/* the last offset of a region of SIZE bytes (SIZE >= 1), at most MASK */
static uint64_t region_last(uint64_t size, uint64_t mask)
{
	return size - 1 > mask ? mask : size - 1;
}

/* S + L, at most MASK (the whole ring) */
static uint64_t arc_add(uint64_t s, uint64_t l, uint64_t mask)
{
	return l >= mask - s ? mask : s + l;
}

static int arcs_disjoint(uint64_t sa, uint64_t la, uint64_t sb, uint64_t lb, uint64_t mask)
{
	return ((sb - sa) & mask) > la && ((sa - sb) & mask) > lb;
}

static int region_ctz(uint64_t x)
{
	int n = 0;

	while (n < 64 && !(x & 1)) {
		x >>= 1;
		n++;
	}
	return n;
}

/* the arc that holds START: from its known bits (between k1 and ~k0) and
 * from its range; the smaller one when one of them wraps. Facts that
 * contradict each other (no input holds them) give the whole ring. */
static void start_arc(const struct ctil_region *r, uint64_t mask, uint64_t *s, uint64_t *l)
{
	uint64_t k0 = r->k0 & mask, k1 = r->k1 & mask;
	uint64_t s1 = 0, l1 = mask;

	if (!(k0 & k1)) {
		s1 = k1;
		l1 = (mask & ~k0) - k1;
	}
	if (r->ranged) {
		uint64_t s2 = r->lo & mask, l2 = r->span > mask ? mask : r->span;
		if (l2 <= mask - s2) {
			/* no wrap: the two intervals meet */
			uint64_t lo = s1 > s2 ? s1 : s2;
			uint64_t e1 = s1 + l1, e2 = s2 + l2;
			uint64_t hi = e1 < e2 ? e1 : e2;
			if (lo > hi) {
				*s = 0;
				*l = mask;
				return;
			}
			s1 = lo;
			l1 = hi - lo;
		} else if (l2 < l1) {
			s1 = s2;
			l1 = l2;
		}
	}
	*s = s1;
	*l = l1;
}

/* the number of low bits of START that are known */
static int known_low(const struct ctil_region *r, uint64_t mask, int bits)
{
	uint64_t unknown = ~(r->k0 | r->k1) & mask;

	if (r->k0 & r->k1 & mask)
		return 0;
	return unknown ? region_ctz(unknown) : bits;
}

int ctil_region_alias(const struct ctil_region *a, const struct ctil_region *b,
                      int bits, int *why)
{
	uint64_t mask, la, lb, sa, spa, sb, spb;
	int w = CTIL_WHY_NONE, kind = CTIL_ALIAS_UNKNOWN, ka, kb, k;

	if (bits < 1 || bits > 64)
		goto out;
	mask = region_mask(bits);
	if (a->size == 0 || b->size == 0) {
		kind = CTIL_ALIAS_DISJOINT;
		w = CTIL_WHY_EMPTY;
		goto out;
	}
	la = region_last(a->size, mask);
	lb = region_last(b->size, mask);
	/* (la + 1) + (lb + 1) > 2^bits */
	if (la >= mask - lb) {
		kind = CTIL_ALIAS_OVERLAP;
		w = CTIL_WHY_FULL;
		goto out;
	}
	if (a->base >= 0 && a->base == b->base) {
		kind = arcs_disjoint(a->off & mask, la, b->off & mask, lb, mask)
		       ? CTIL_ALIAS_DISJOINT : CTIL_ALIAS_OVERLAP;
		w = CTIL_WHY_BASE;
		goto out;
	}
	start_arc(a, mask, &sa, &spa);
	start_arc(b, mask, &sb, &spb);
	if (spa == 0 && spb == 0) {
		kind = arcs_disjoint(sa, la, sb, lb, mask) ? CTIL_ALIAS_DISJOINT : CTIL_ALIAS_OVERLAP;
		w = CTIL_WHY_CONST;
		goto out;
	}
	if (arcs_disjoint(sa, arc_add(spa, la, mask), sb, arc_add(spb, lb, mask), mask)) {
		kind = CTIL_ALIAS_DISJOINT;
		w = CTIL_WHY_RANGE;
		goto out;
	}
	ka = known_low(a, mask, bits);
	kb = known_low(b, mask, bits);
	k = ka < kb ? ka : kb;
	if (k >= 1) {
		uint64_t m = region_mask(k);
		if (arcs_disjoint(a->k1 & m, la > m ? m : la, b->k1 & m, lb > m ? m : lb, m)) {
			kind = CTIL_ALIAS_DISJOINT;
			w = CTIL_WHY_ALIGN;
			goto out;
		}
	}
out:
	if (why)
		*why = w;
	return kind;
}

int ctil_region_delta(const struct ctil_region *a, const struct ctil_region *b,
                      int bits, uint64_t *d)
{
	uint64_t mask, sa, spa, sb, spb;

	if (bits < 1 || bits > 64)
		return 0;
	mask = region_mask(bits);
	if (a->base >= 0 && a->base == b->base) {
		*d = (b->off - a->off) & mask;
		return 1;
	}
	start_arc(a, mask, &sa, &spa);
	start_arc(b, mask, &sb, &spb);
	if (spa == 0 && spb == 0) {
		*d = (sb - sa) & mask;
		return 1;
	}
	return 0;
}

int ctil_region_contains(const struct ctil_region *a, const struct ctil_region *b,
                         int bits)
{
	uint64_t mask, la, lb, d;

	if (bits < 1 || bits > 64)
		return 0;
	if (b->size == 0)
		return 1;
	if (a->size == 0)
		return 0;
	mask = region_mask(bits);
	la = region_last(a->size, mask);
	lb = region_last(b->size, mask);
	if (la == mask)
		return 1;
	if (!ctil_region_delta(a, b, bits, &d))
		return 0;
	return d <= la && lb <= la - d;
}

int ctil_region_all_disjoint(const struct ctil_region *r, int n, int bits,
                             int *ia, int *ib)
{
	int i, j;

	for (i = 0; i < n; i++)
		for (j = i + 1; j < n; j++)
			if (ctil_region_alias(&r[i], &r[j], bits, NULL) != CTIL_ALIAS_DISJOINT) {
				if (ia)
					*ia = i;
				if (ib)
					*ib = j;
				return 0;
			}
	return 1;
}

#ifndef CTIL_REGION_STANDALONE

static uint64_t region_u64(L x, const char *what, L form)
{
	if (!INTP(x))
		ctil_error(form, "%%region: %s must be an integer, got %s", what, print_to_string(x, 1));
	return iv_lo(INT_IV(x));
}

static int region_bits(L x, L form)
{
	uint64_t b = region_u64(x, "bits", form);

	if (b < 1 || b > 64)
		ctil_error(form, "%%region: bits must be 1 to 64, got %s", print_to_string(x, 1));
	return (int)b;
}

/* (base off size k0 k1 lo span): LO and SPAN nil when START has no range */
static void region_parse(L x, struct ctil_region *r, L form)
{
	L f[7];
	int nf = 0;
	L p = x;

	while (CONSP(p) && nf < 7) {
		f[nf++] = CAR(p);
		p = CDR(p);
	}
	if (nf != 7)
		ctil_error(form, "%%region: a region is (base off size k0 k1 lo span), got %s",
		           print_to_string(x, 1));
	r->base = (int32_t)(int64_t)region_u64(f[0], "base", form);
	r->off = region_u64(f[1], "off", form);
	r->size = region_u64(f[2], "size", form);
	r->k0 = region_u64(f[3], "k0", form);
	r->k1 = region_u64(f[4], "k1", form);
	r->ranged = f[5] != NIL && f[6] != NIL;
	r->lo = r->ranged ? region_u64(f[5], "lo", form) : 0;
	r->span = r->ranged ? region_u64(f[6], "span", form) : 0;
}

static const char *const region_kinds[] = {":UNKNOWN", ":DISJOINT", ":OVERLAP"};
static const char *const region_whys[] = {NULL, ":EMPTY", ":FULL", ":BASE", ":CONST", ":RANGE", ":ALIGN"};

/* (%region-alias a b bits) -> (kind why) */
DEF(p_region_alias)
{
	struct ctil_region a, b;
	int why, kind, bits = region_bits(A2, form);

	region_parse(A0, &a, form);
	region_parse(A1, &b, form);
	kind = ctil_region_alias(&a, &b, bits, &why);
	return cons(intern(region_kinds[kind]),
	            cons(why ? intern(region_whys[why]) : NIL, NIL));
}

/* (%region-delta a b bits) -> START(B) - START(A) mod 2^bits, or nil */
DEF(p_region_delta)
{
	struct ctil_region a, b;
	uint64_t d;
	int bits = region_bits(A2, form);

	region_parse(A0, &a, form);
	region_parse(A1, &b, form);
	return ctil_region_delta(&a, &b, bits, &d) ? mk_int(iv_from_u64(d)) : NIL;
}

/* (%region-contains a b bits) -> t when B is inside A for every input */
DEF(p_region_contains)
{
	struct ctil_region a, b;
	int bits = region_bits(A2, form);

	region_parse(A0, &a, form);
	region_parse(A1, &b, form);
	return ctil_region_contains(&a, &b, bits) ? T : NIL;
}

void region_init(void)
{
	defprim("%REGION-ALIAS", p_region_alias, 3, 3);
	defprim("%REGION-DELTA", p_region_delta, 3, 3);
	defprim("%REGION-CONTAINS", p_region_contains, 3, 3);
}

#endif /* !CTIL_REGION_STANDALONE */
