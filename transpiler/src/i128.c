/* Portable 128-bit two's complement integers for transpile-time arithmetic.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "lisp.h"

#include <string.h>

typedef struct {
	uint64_t lo, hi;
} u128;

static u128 U(i128 a)
{
	u128 r;
	r.lo = a.lo;
	r.hi = (uint64_t)a.hi;
	return r;
}

static i128 S(u128 a)
{
	i128 r;
	r.lo = a.lo;
	r.hi = (int64_t)a.hi;
	return r;
}

i128 i128_from_i64(int64_t v)
{
	i128 r;
	r.lo = (uint64_t)v;
	r.hi = v < 0 ? -1 : 0;
	return r;
}

i128 i128_from_u64(uint64_t v)
{
	i128 r;
	r.lo = v;
	r.hi = 0;
	return r;
}

int i128_sign(i128 a)
{
	if (a.hi < 0)
		return -1;
	return (a.hi | (int64_t)a.lo) != 0 || a.lo ? 1 : 0;
}

int i128_cmp(i128 a, i128 b)
{
	if (a.hi != b.hi)
		return a.hi < b.hi ? -1 : 1;
	if (a.lo != b.lo)
		return a.lo < b.lo ? -1 : 1;
	return 0;
}

int i128_eq(i128 a, i128 b) { return a.hi == b.hi && a.lo == b.lo; }

int i128_fits_i64(i128 a)
{
	return (a.hi == 0 && !(a.lo >> 63)) || (a.hi == -1 && (a.lo >> 63));
}

int i128_fits_u64(i128 a) { return a.hi == 0; }

int64_t i128_to_i64(i128 a) { return (int64_t)a.lo; }

static u128 uadd(u128 a, u128 b)
{
	u128 r;
	r.lo = a.lo + b.lo;
	r.hi = a.hi + b.hi + (r.lo < a.lo);
	return r;
}

i128 i128_add(i128 a, i128 b, int *ovf)
{
	i128 r = S(uadd(U(a), U(b)));
	if ((a.hi < 0) == (b.hi < 0) && (r.hi < 0) != (a.hi < 0))
		*ovf = 1;
	return r;
}

i128 i128_not(i128 a)
{
	a.lo = ~a.lo;
	a.hi = ~a.hi;
	return a;
}

i128 i128_neg(i128 a, int *ovf)
{
	if (a.hi == INT64_MIN && a.lo == 0)
		*ovf = 1;
	return S(uadd(U(i128_not(a)), U(i128_from_u64(1))));
}

i128 i128_sub(i128 a, i128 b, int *ovf)
{
	int o = 0;
	i128 nb, r;
	if (b.hi == INT64_MIN && b.lo == 0) {
		/* a - min = a + max + 1 */
		r = S(uadd(U(a), U(i128_not(b))));
		r = S(uadd(U(r), U(i128_from_u64(1))));
		if (a.hi >= 0)
			*ovf = 1;
		return r;
	}
	nb = i128_neg(b, &o);
	return i128_add(a, nb, ovf);
}

/* 64x64 -> 128 */
static u128 mul64(uint64_t a, uint64_t b)
{
	uint64_t a0 = a & 0xffffffffu, a1 = a >> 32;
	uint64_t b0 = b & 0xffffffffu, b1 = b >> 32;
	uint64_t p00 = a0 * b0, p01 = a0 * b1, p10 = a1 * b0, p11 = a1 * b1;
	uint64_t mid = (p00 >> 32) + (p01 & 0xffffffffu) + (p10 & 0xffffffffu);
	u128 r;
	r.lo = (p00 & 0xffffffffu) | (mid << 32);
	r.hi = p11 + (p01 >> 32) + (p10 >> 32) + (mid >> 32);
	return r;
}

static u128 uabs(i128 a)
{
	int o = 0;
	return a.hi < 0 ? U(i128_neg(a, &o)) : U(a);
}

i128 i128_mul(i128 a, i128 b, int *ovf)
{
	int neg = (a.hi < 0) != (b.hi < 0);
	u128 x = uabs(a), y = uabs(b), r;
	int o = 0;
	/* overflow unless at most one high word is nonzero and the sum fits */
	if (x.hi && y.hi) {
		*ovf = 1;
		return i128_from_i64(0);
	}
	r = mul64(x.lo, y.lo);
	{
		u128 c1 = mul64(x.hi, y.lo), c2 = mul64(x.lo, y.hi);
		if (c1.hi || c2.hi)
			*ovf = 1;
		r.hi += c1.lo;
		if (r.hi < c1.lo)
			*ovf = 1;
		r.hi += c2.lo;
		if (r.hi < c2.lo)
			*ovf = 1;
	}
	if (neg) {
		if (r.hi > (uint64_t)1 << 63 || (r.hi == (uint64_t)1 << 63 && r.lo))
			*ovf = 1;
		return i128_neg(S(r), &o);
	}
	if (r.hi >> 63)
		*ovf = 1;
	return S(r);
}

static int ucmp(u128 a, u128 b)
{
	if (a.hi != b.hi)
		return a.hi < b.hi ? -1 : 1;
	if (a.lo != b.lo)
		return a.lo < b.lo ? -1 : 1;
	return 0;
}

static u128 ushl1(u128 a, int bit)
{
	a.hi = (a.hi << 1) | (a.lo >> 63);
	a.lo = (a.lo << 1) | (uint64_t)bit;
	return a;
}

static u128 usub(u128 a, u128 b)
{
	u128 r;
	r.lo = a.lo - b.lo;
	r.hi = a.hi - b.hi - (a.lo < b.lo);
	return r;
}

static void udivmod(u128 n, u128 d, u128 *q, u128 *r)
{
	int i;
	q->lo = q->hi = 0;
	r->lo = r->hi = 0;
	for (i = 127; i >= 0; i--) {
		int bit = i >= 64 ? (int)((n.hi >> (i - 64)) & 1) : (int)((n.lo >> i) & 1);
		*r = ushl1(*r, bit);
		*q = ushl1(*q, 0);
		if (ucmp(*r, d) >= 0) {
			*r = usub(*r, d);
			q->lo |= 1;
		}
	}
}

i128 i128_div(i128 a, i128 b, int floor, i128 *rem, int *ovf)
{
	u128 q, r;
	int o = 0;
	i128 qs, rs;
	int nq = (a.hi < 0) != (b.hi < 0);
	if (i128_sign(b) == 0) {
		*ovf = 1;
		return i128_from_i64(0);
	}
	udivmod(uabs(a), uabs(b), &q, &r);
	qs = nq ? i128_neg(S(q), &o) : S(q);
	rs = a.hi < 0 ? i128_neg(S(r), &o) : S(r);
	if (nq ? (q.hi > (uint64_t)1 << 63 || (q.hi == (uint64_t)1 << 63 && q.lo))
	       : (q.hi >> 63) != 0)
		*ovf = 1;
	if (floor && i128_sign(rs) != 0 && (rs.hi < 0) != (b.hi < 0)) {
		qs = i128_sub(qs, i128_from_i64(1), ovf);
		rs = i128_add(rs, b, ovf);
	}
	if (rem)
		*rem = rs;
	return qs;
}

i128 i128_and(i128 a, i128 b)
{
	a.lo &= b.lo;
	a.hi &= b.hi;
	return a;
}

i128 i128_or(i128 a, i128 b)
{
	a.lo |= b.lo;
	a.hi |= b.hi;
	return a;
}

i128 i128_xor(i128 a, i128 b)
{
	a.lo ^= b.lo;
	a.hi ^= b.hi;
	return a;
}

i128 i128_shl(i128 a, int n, int *ovf)
{
	u128 x = U(a), r;
	if (n == 0)
		return a;
	if (n >= 128) {
		if (i128_sign(a))
			*ovf = 1;
		return i128_from_i64(0);
	}
	if (n >= 64) {
		r.hi = x.lo << (n - 64);
		r.lo = 0;
	} else {
		r.hi = (x.hi << n) | (x.lo >> (64 - n));
		r.lo = x.lo << n;
	}
	if (i128_cmp(i128_sar(S(r), n), a) != 0)
		*ovf = 1;
	return S(r);
}

i128 i128_sar(i128 a, int n)
{
	i128 r;
	if (n == 0)
		return a;
	if (n >= 128)
		return i128_from_i64(a.hi < 0 ? -1 : 0);
	if (n >= 64) {
		r.lo = (uint64_t)(a.hi >> (n - 64));
		if (n == 64)
			r.lo = (uint64_t)a.hi;
		r.hi = a.hi < 0 ? -1 : 0;
	} else {
		r.lo = (a.lo >> n) | ((uint64_t)a.hi << (64 - n));
		r.hi = a.hi >> n;
	}
	return r;
}

int i128_bit(i128 a, int n)
{
	if (n >= 128)
		return a.hi < 0;
	if (n >= 64)
		return (int)(((uint64_t)a.hi >> (n - 64)) & 1);
	return (int)((a.lo >> n) & 1);
}

int i128_length(i128 a)
{
	int n;
	if (a.hi < 0)
		a = i128_not(a);
	for (n = 127; n >= 0; n--)
		if (i128_bit(a, n))
			return n + 1;
	return 0;
}

int i128_logcount(i128 a)
{
	int n, c = 0;
	if (a.hi < 0)
		a = i128_not(a);
	for (n = 0; n < 128; n++)
		c += i128_bit(a, n);
	return c;
}

char *i128_to_str(i128 a, int radix, char *buf)
{
	char tmp[140];
	int n = 0, neg = a.hi < 0;
	u128 x = uabs(a), d, q, r;
	d.hi = 0;
	d.lo = (uint64_t)radix;
	if (!x.lo && !x.hi)
		tmp[n++] = '0';
	while (x.lo || x.hi) {
		udivmod(x, d, &q, &r);
		tmp[n++] = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[r.lo];
		x = q;
	}
	{
		char *p = buf;
		if (neg)
			*p++ = '-';
		while (n)
			*p++ = tmp[--n];
		*p = 0;
	}
	return buf;
}

double i128_to_double(i128 a)
{
	u128 x = uabs(a);
	double v = (double)x.hi * 18446744073709551616.0 + (double)x.lo;
	return a.hi < 0 ? -v : v;
}
