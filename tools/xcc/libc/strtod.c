/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * strtod.c: strtod, strtof and atof ([C23] 7.24.1.5), xcc's C library,
 * correctly rounded: to nearest, ties to even, from every digit written.
 *
 * The method is Clinger's ([CLINGER90] in docs/refs.md): an approximation
 * from the first 19 digits, then corrected one unit at a time by comparing
 * the exact value D * 10^E with the halfway point next to the candidate, in
 * integers as large as they need (base 2^32). Only the first 800 digits are
 * kept, and a 1 after them where any later digit is not 0: a halfway point
 * of a binary64 has at most 767 significant digits, so that decides every
 * case as all the digits would.
 */
#include <ctype.h>
#include <errno.h>
#include <float.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define NDIG 800
#define LIMBS 340	/* 10880 bits: the digits times 5^1100, with room */

struct bnum {
	uint32_t l[LIMBS];
	int n;
};

static void
bn_small(struct bnum *b, uint32_t v)
{
	b->l[0] = v;
	b->n = v != 0;
}

static void
bn_mul(struct bnum *b, uint32_t m)
{
	uint64_t carry = 0;
	int i;

	for (i = 0; i < b->n; i++) {
		uint64_t v = (uint64_t)b->l[i] * m + carry;

		b->l[i] = (uint32_t)v;
		carry = v >> 32;
	}
	if (carry)
		b->l[b->n++] = (uint32_t)carry;
}

static void
bn_add(struct bnum *b, uint32_t a)
{
	int i;

	for (i = 0; a && i < b->n; i++) {
		uint64_t v = (uint64_t)b->l[i] + a;

		b->l[i] = (uint32_t)v;
		a = (uint32_t)(v >> 32);
	}
	if (a)
		b->l[b->n++] = a;
}

static void
bn_shl(struct bnum *b, int k)
{
	int w = k / 32, s = k % 32, i;

	if (b->n == 0)
		return;
	if (s) {
		uint32_t carry = 0;

		for (i = 0; i < b->n; i++) {
			uint32_t v = b->l[i];

			b->l[i] = v << s | carry;
			carry = v >> (32 - s);
		}
		if (carry)
			b->l[b->n++] = carry;
	}
	if (w) {
		for (i = b->n - 1; i >= 0; i--)
			b->l[i + w] = b->l[i];
		for (i = 0; i < w; i++)
			b->l[i] = 0;
		b->n += w;
	}
}

static void
bn_pow(struct bnum *b, uint32_t base, int e)
{
	for (; e >= 13; e -= 13) {
		uint32_t f = 1;
		int k;

		for (k = 0; k < 13; k++)
			f *= base;
		bn_mul(b, f);
	}
	while (e-- > 0)
		bn_mul(b, base);
}

static int
bn_cmp(const struct bnum *a, const struct bnum *b)
{
	int i;

	if (a->n != b->n)
		return a->n < b->n ? -1 : 1;
	for (i = a->n - 1; i >= 0; i--)
		if (a->l[i] != b->l[i])
			return a->l[i] < b->l[i] ? -1 : 1;
	return 0;
}

/* the format: its significand's bits with the hidden one, its least
 * exponent of a unit of the last place, its largest exponent */
struct fmt {
	int p, emin, emax;
};

static const struct fmt F64 = {53, -1074, 1023};
static const struct fmt F32 = {24, -149, 127};

/* D * 10^E against (2m + 1) * 2^(e - 1), the halfway point above m * 2^e */
static int
cmp_half(const char *dig, int nd, int E, uint64_t m, int e)
{
	static struct bnum x, y;
	int i, two = e - 1;

	bn_small(&x, 0);
	for (i = 0; i < nd; i++) {
		bn_mul(&x, 10);
		bn_add(&x, (uint32_t)(dig[i] - '0'));
	}
	bn_small(&y, (uint32_t)((2 * m + 1) & 0xFFFFFFFFu));
	if ((2 * m + 1) >> 32) {
		y.l[1] = (uint32_t)((2 * m + 1) >> 32);
		y.n = 2;
	}
	/* x * 10^E = x * 5^E * 2^E: the powers of 5 on the side that has them */
	if (E >= 0) {
		bn_pow(&x, 5, E);
		two -= E;
	} else {
		bn_pow(&y, 5, -E);
		two -= E;
	}
	if (two >= 0)
		bn_shl(&y, two);
	else
		bn_shl(&x, -two);
	return bn_cmp(&x, &y);
}

/* the value of the digits rounded to the format: its significand and the
 * exponent of a unit of its last place (m * 2^e); m = 2^p at e = emax - p + 2
 * says infinite */
static void
round_decimal(const char *dig, int nd, int E, const struct fmt *f, uint64_t *mo, int *eo)
{
	uint64_t u = 0, m;
	int i, k, e, c, steps;
	double a;

	/* an approximation: the first 19 digits, scaled */
	for (i = 0; i < nd && i < 19; i++)
		u = u * 10 + (uint64_t)(dig[i] - '0');
	k = E + nd - i;
	a = (double)u;
	for (; k > 0 && a <= 1.7976931348623157e308; k--)
		a *= 10;
	for (; k < 0 && a != 0; k++)
		a /= 10;
	if (a > 1.7976931348623157e308)
		a = 1.7976931348623157e308;
	/* as m * 2^e in the format */
	{
		uint64_t bits;
		int be;

		memcpy(&bits, &a, sizeof bits);
		be = (int)(bits >> 52 & 0x7FF);
		m = bits & 0xFFFFFFFFFFFFFull;
		if (be) {
			m |= 1ull << 52;
			e = be - 1075;
		} else {
			e = -1074;
		}
		/* to the format's precision and range (truncated: the steps
		 * below correct it) */
		while (m >= (1ull << f->p)) {
			m >>= 1;
			e++;
		}
		while (m && m < (1ull << (f->p - 1)) && e > f->emin) {
			m <<= 1;
			e--;
		}
		while (e < f->emin) {
			m >>= 1;
			e++;
		}
		if (e > f->emax - f->p + 1) {
			m = (1ull << f->p) - 1;
			e = f->emax - f->p + 1;
		}
	}
	/* one unit at a time to the nearest value of the format */
	for (steps = 0; steps < 4096; steps++) {
		c = cmp_half(dig, nd, E, m, e);
		if (c > 0) {
			/* above the halfway point above: one unit up */
			if (m == (1ull << f->p) - 1) {
				if (e == f->emax - f->p + 1) {
					m = 1ull << f->p;	/* infinite */
					break;
				}
				m = 1ull << (f->p - 1);
				e++;
			} else {
				m++;
			}
			continue;
		}
		if (c == 0) {
			/* a tie: the even one */
			if (m & 1) {
				m++;
				if (m == 1ull << f->p) {
					if (e == f->emax - f->p + 1)
						break;
					m >>= 1;
					e++;
				}
			}
			break;
		}
		/* below the halfway point above: is it below the one below? */
		if (m == 0)
			break;
		{
			uint64_t lm = m - 1;
			int le = e;

			if (m == 1ull << (f->p - 1) && e > f->emin) {
				lm = (1ull << f->p) - 1;
				le = e - 1;
			}
			c = cmp_half(dig, nd, E, lm, le);
			if (c < 0) {
				m = lm;
				e = le;
				continue;
			}
			if (c == 0 && (m & 1)) {
				m = lm;
				e = le;
			}
			break;
		}
	}
	*mo = m;
	*eo = e;
}

/* the digits of s (and the point and the exponent), as digits without
 * leading zeros and the decimal exponent of the last; -> where it stops */
static const char *
scan_decimal(const char *s, char *dig, int *nd, int *E)
{
	int n = 0, any = 0, sticky = 0, point = -1, i = 0;
	long exp = 0;

	for (;; s++, i++) {
		if (*s == '.' && point < 0) {
			point = i;
			continue;
		}
		if (!isdigit((unsigned char)*s))
			break;
		any = 1;
		if (n == 0 && *s == '0') {
			if (point >= 0)
				exp--;
			continue;
		}
		if (n < NDIG) {
			dig[n++] = *s;
			if (point >= 0)
				exp--;
		} else {
			if (*s != '0')
				sticky = 1;
			if (point < 0)
				exp++;
		}
	}
	if (!any)
		return NULL;
	if (sticky && n == NDIG)
		dig[n++] = '1';	/* the digits after the 800th: not 0 */
	if ((*s == 'e' || *s == 'E') &&
	    (isdigit((unsigned char)s[1]) || ((s[1] == '+' || s[1] == '-') && isdigit((unsigned char)s[2])))) {
		int neg = 0;
		long x = 0;

		s++;
		if (*s == '+' || *s == '-')
			neg = *s++ == '-';
		for (; isdigit((unsigned char)*s); s++)
			if (x < 100000)
				x = x * 10 + (*s - '0');
		exp += neg ? -x : x;
	}
	if (sticky && n == NDIG + 1)
		exp--;		/* the extra 1 is one place further */
	*nd = n;
	*E = exp < -100000 ? -100000 : exp > 100000 ? 100000 : (int)exp;
	return s;
}

static int
match(const char *s, const char *w)
{
	for (; *w; s++, w++)
		if (tolower((unsigned char)*s) != *w)
			return 0;
	return 1;
}

/* the value of s in the format, as its bits; *end where it stops */
static uint64_t
convert(const char *s, char **end, const struct fmt *f)
{
	static char dig[NDIG + 2];
	const char *p = s, *q;
	int neg = 0, nd, E, e, ebits = f->p == 53 ? 11 : 8;
	uint64_t m, sign, bits;

	while (isspace((unsigned char)*p))
		p++;
	if (*p == '+' || *p == '-')
		neg = *p++ == '-';
	sign = (uint64_t)neg << (f->p == 53 ? 63 : 31);
	if (match(p, "inf")) {
		p += match(p, "infinity") ? 8 : 3;
		if (end)
			*end = (char *)p;
		return sign | (((1ull << ebits) - 1) << (f->p - 1));
	}
	if (match(p, "nan")) {
		p += 3;
		if (*p == '(') {
			for (q = p + 1; isalnum((unsigned char)*q) || *q == '_'; q++)
				;
			if (*q == ')')
				p = q + 1;
		}
		if (end)
			*end = (char *)p;
		return sign | (((1ull << ebits) - 1) << (f->p - 1)) | (1ull << (f->p - 2));
	}
	if (p[0] == '0' && (p[1] == 'x' || p[1] == 'X') &&
	    (isxdigit((unsigned char)p[2]) || (p[2] == '.' && isxdigit((unsigned char)p[3])))) {
		/* hexadecimal: the bits as written, rounded once */
		uint64_t v = 0;
		int shift = 0, sticky = 0, point = 0, any = 0, x2;
		long be = 0;

		for (p += 2;; p++) {
			int d;

			if (*p == '.' && !point) {
				point = 1;
				continue;
			}
			if (!isxdigit((unsigned char)*p))
				break;
			d = isdigit((unsigned char)*p) ? *p - '0' : tolower((unsigned char)*p) - 'a' + 10;
			any = 1;
			if (v >> 56) {
				sticky |= d != 0;
				if (!point)
					shift += 4;
			} else {
				v = v << 4 | (uint64_t)d;
				if (point)
					shift -= 4;
			}
		}
		(void)any;
		if ((*p == 'p' || *p == 'P') &&
		    (isdigit((unsigned char)p[1]) || ((p[1] == '+' || p[1] == '-') && isdigit((unsigned char)p[2])))) {
			int ng = 0;
			long x = 0;

			p++;
			if (*p == '+' || *p == '-')
				ng = *p++ == '-';
			for (; isdigit((unsigned char)*p); p++)
				if (x < 100000)
					x = x * 10 + (*p - '0');
			be = ng ? -x : x;
		}
		if (end)
			*end = (char *)p;
		if (v == 0)
			return sign;
		x2 = (int)(be + shift);
		/* v * 2^x2, sticky below: to p bits at the format's range */
		{
			int lz = 0, drop;
			uint64_t rest, half;

			while (!(v >> 63)) {
				v <<= 1;
				lz++;
			}
			e = x2 - lz + 63 - (f->p - 1);	/* the exponent of the last place kept */
			if (e < f->emin)
				e = f->emin;
			drop = e - (x2 - lz);
			half = 1ull << 63;
			if (drop > 64) {
				m = 0;		/* below half the least unit */
			} else if (drop == 64) {
				m = v > half || (v == half && sticky);
			} else {
				m = v >> drop;
				rest = v << (64 - drop);
				if (rest > half || (rest == half && (sticky || (m & 1))))
					m++;
			}
			if (m >> f->p) {
				m >>= 1;
				e++;
			}
		}
		goto pack;
	}
	q = scan_decimal(p, dig, &nd, &E);
	if (q == NULL) {
		if (end)
			*end = (char *)s;
		return 0;
	}
	if (end)
		*end = (char *)q;
	if (nd == 0)
		return sign;
	/* far outside every format: no integer that large needed */
	if (E + nd - 1 > 310) {
		errno = ERANGE;
		return sign | (((1ull << ebits) - 1) << (f->p - 1));
	}
	if (E + nd - 1 < -330) {
		errno = ERANGE;
		return sign;
	}
	round_decimal(dig, nd, E, f, &m, &e);
pack:
	if (m == 0) {
		errno = ERANGE;
		return sign;
	}
	if (m >> (f->p - 1) == 0) {
		/* a subnormal: the exponent field 0 */
		if (m < (1ull << (f->p - 1)))
			errno = ERANGE;
		return sign | m;
	}
	if (m >> f->p || e > f->emax - f->p + 1) {
		errno = ERANGE;
		return sign | (((1ull << ebits) - 1) << (f->p - 1));
	}
	bits = (uint64_t)(e - f->emin + 1) << (f->p - 1);
	return sign | bits | (m & ((1ull << (f->p - 1)) - 1));
}

double
strtod(const char *restrict s, char **restrict end)
{
	uint64_t b = convert(s, end, &F64);
	double v;

	memcpy(&v, &b, sizeof v);
	return v;
}

float
strtof(const char *restrict s, char **restrict end)
{
	uint32_t b = (uint32_t)convert(s, end, &F32);
	float v;

	memcpy(&v, &b, sizeof v);
	return v;
}

double
atof(const char *s)
{
	return strtod(s, NULL);
}
