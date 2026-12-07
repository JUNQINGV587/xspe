/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * stdlib.c: <stdlib.h>'s conversions, sort and search, and integer
 * arithmetic ([C23] 7.24.1, 7.24.5, 7.24.6), xcc's C library.
 */
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

int errno;

/* strtoull's digits of s in base b with the sign: the magnitude, saturated
 * at max (+1 for a negative's least value), ERANGE past it; *end after the
 * last digit, or s where there is none ([C23] 7.24.1.7) */
static unsigned long long
scan(const char *s, char **end, int base, unsigned long long max_pos,
    unsigned long long max_neg, int *neg)
{
	const char *p = s;
	unsigned long long v = 0, lim;
	int any = 0, over = 0, d;

	while (isspace((unsigned char)*p))
		p++;
	*neg = 0;
	if (*p == '+' || *p == '-')
		*neg = *p++ == '-';
	if ((base == 0 || base == 16) && p[0] == '0' && (p[1] == 'x' || p[1] == 'X') &&
	    isxdigit((unsigned char)p[2])) {
		p += 2;
		base = 16;
	} else if ((base == 0 || base == 2) && p[0] == '0' && (p[1] == 'b' || p[1] == 'B') &&
	    (p[2] == '0' || p[2] == '1')) {
		p += 2;		/* C23's 0b */
		base = 2;
	} else if (base == 0) {
		base = p[0] == '0' ? 8 : 10;
	}
	if (base < 2 || base > 36) {
		errno = EINVAL;
		if (end)
			*end = (char *)s;
		return 0;
	}
	lim = *neg ? max_neg : max_pos;
	for (;; p++) {
		if (isdigit((unsigned char)*p))
			d = *p - '0';
		else if (isalpha((unsigned char)*p))
			d = tolower((unsigned char)*p) - 'a' + 10;
		else
			break;
		if (d >= base)
			break;
		any = 1;
		if (v > (lim - (unsigned long long)d) / (unsigned long long)base)
			over = 1;
		else
			v = v * (unsigned long long)base + (unsigned long long)d;
	}
	if (end)
		*end = (char *)(any ? p : s);
	if (over) {
		errno = ERANGE;
		return lim;
	}
	return v;
}

long long
strtoll(const char *restrict s, char **restrict e, int b)
{
	int neg;
	unsigned long long v = scan(s, e, b, LLONG_MAX, (unsigned long long)LLONG_MAX + 1, &neg);

	return neg ? (long long)(0 - v) : (long long)v;
}

long
strtol(const char *restrict s, char **restrict e, int b)
{
	int neg;
	unsigned long long v = scan(s, e, b, LONG_MAX, (unsigned long long)LONG_MAX + 1, &neg);

	return neg ? (long)(0 - v) : (long)v;
}

/* a negative number is the magnitude negated as unsigned (7.24.1.7) */
unsigned long long
strtoull(const char *restrict s, char **restrict e, int b)
{
	int neg, was = errno;
	unsigned long long v;

	errno = 0;
	v = scan(s, e, b, ULLONG_MAX, ULLONG_MAX, &neg);
	if (errno == ERANGE)
		return ULLONG_MAX;
	if (errno == 0)
		errno = was;
	return neg ? 0 - v : v;
}

unsigned long
strtoul(const char *restrict s, char **restrict e, int b)
{
	int neg, was = errno;
	unsigned long long v;

	errno = 0;
	v = scan(s, e, b, ULONG_MAX, ULONG_MAX, &neg);
	if (errno == ERANGE)
		return ULONG_MAX;
	if (errno == 0)
		errno = was;
	return neg ? (unsigned long)(0 - v) : (unsigned long)v;
}

int atoi(const char *s) { return (int)strtol(s, NULL, 10); }
long atol(const char *s) { return strtol(s, NULL, 10); }
long long atoll(const char *s) { return strtoll(s, NULL, 10); }

int abs(int x) { return x < 0 ? -x : x; }
long labs(long x) { return x < 0 ? -x : x; }
long long llabs(long long x) { return x < 0 ? -x : x; }

/* ---- qsort: stable, in place ----
 *
 * A merge sort that merges in place by rotations (SymMerge, Kim and Kutzner
 * 2004 [SYMMERGE]): O(n log^2 n) comparisons and no memory of its own.
 * Stable, so its order is the one order of a stable sort, the order
 * glibc's merge sort gives, whatever the ties. */

static void
swap(char *a, char *b, size_t sz)
{
	while (sz--) {
		char t = *a;

		*a++ = *b;
		*b++ = t;
	}
}

static void
reverse(char *b, size_t lo, size_t hi, size_t sz)
{
	while (lo + 1 < hi) {
		swap(b + lo * sz, b + (hi - 1) * sz, sz);
		lo++;
		hi--;
	}
}

/* [lo, m) and [m, hi) exchanged, each kept in order */
static void
rotate(char *b, size_t lo, size_t m, size_t hi, size_t sz)
{
	reverse(b, lo, m, sz);
	reverse(b, m, hi, sz);
	reverse(b, lo, hi, sz);
}

typedef int (*cmp_fn)(const void *, const void *);

/* the sorted runs [lo, m) and [m, hi) merged, stably */
static void
symmerge(char *b, size_t lo, size_t m, size_t hi, size_t sz, cmp_fn cmp)
{
	size_t mid, n, start, r, end, p, half;

	if (lo >= m || m >= hi)
		return;
	if (m - lo == 1) {
		/* the one element goes after every element less than it */
		size_t i = m, j = hi;

		while (i < j) {
			size_t h = i + (j - i) / 2;

			if (cmp(b + h * sz, b + lo * sz) < 0)
				i = h + 1;
			else
				j = h;
		}
		rotate(b, lo, m, i, sz);
		return;
	}
	if (hi - m == 1) {
		/* the one element goes before every element greater than it */
		size_t i = lo, j = m;

		while (i < j) {
			size_t h = i + (j - i) / 2;

			if (cmp(b + m * sz, b + h * sz) < 0)
				j = h;
			else
				i = h + 1;
		}
		rotate(b, i, m, hi, sz);
		return;
	}
	mid = lo + (hi - lo) / 2;
	n = mid + m;
	if (m > mid) {
		start = n - hi;
		r = mid;
	} else {
		start = lo;
		r = m;
	}
	p = n - 1;
	while (start < r) {
		half = start + (r - start) / 2;
		if (cmp(b + (p - half) * sz, b + half * sz) >= 0)
			start = half + 1;
		else
			r = half;
	}
	end = n - start;
	if (start < m && m < end)
		rotate(b, start, m, end, sz);
	if (lo < start && start < mid)
		symmerge(b, lo, start, mid, sz, cmp);
	if (mid < end && end < hi)
		symmerge(b, mid, end, hi, sz, cmp);
}

void
qsort(void *base, size_t n, size_t sz, int (*cmp)(const void *, const void *))
{
	char *b = base;
	size_t width, i, j;

	/* runs of 16 by insertion, then merged in pairs */
	for (i = 0; i < n; i += 16) {
		size_t end = i + 16 < n ? i + 16 : n;

		for (j = i + 1; j < end; j++) {
			size_t k = j;

			while (k > i && cmp(b + (k - 1) * sz, b + k * sz) > 0) {
				swap(b + (k - 1) * sz, b + k * sz, sz);
				k--;
			}
		}
	}
	for (width = 16; width < n; width *= 2)
		for (i = 0; i + width < n; i += 2 * width)
			symmerge(b, i, i + width, i + 2 * width < n ? i + 2 * width : n, sz, cmp);
}

void *
bsearch(const void *k, const void *base, size_t n, size_t sz,
    int (*cmp)(const void *, const void *))
{
	const char *b = base;

	while (n > 0) {
		const char *m = b + (n / 2) * sz;
		int c = cmp(k, m);

		if (c == 0)
			return (void *)m;
		if (c > 0) {
			b = m + sz;
			n -= n / 2 + 1;
		} else {
			n /= 2;
		}
	}
	return NULL;
}
