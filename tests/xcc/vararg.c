/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's calls past the registers: functions with variable arguments
 * (<stdarg.h>, a va_list handed on, va_copy) and with more than eight
 * parameters. check(k) is one answer each (tests/xcc/runfile.lisp, driver.c). */
#include <stdarg.h>
#include <stdint.h>
#include <string.h>

struct pair {
	int32_t x, y;
};

static int64_t
vsum(int n, va_list ap)
{
	int64_t s = 0;

	while (n-- > 0)
		s += va_arg(ap, int);
	return s;
}

static int64_t
sum(int n, ...)
{
	va_list ap;
	int64_t s;

	va_start(ap, n);
	s = vsum(n, ap);
	va_end(ap);
	return s;
}

/* a format of its own: i an int, l a long long, p a pointer to an int, s a
 * struct pair, c a char */
static int64_t
fmt(const char *f, ...)
{
	va_list ap, again;
	int64_t s = 0;
	const char *f0 = f;

	va_start(ap, f);
	va_copy(again, ap);
	for (; *f; f++) {
		switch (*f) {
		case 'i': s = s * 10 + va_arg(ap, int); break;
		case 'l': s = s * 10 + va_arg(ap, long long); break;
		case 'p': s = s * 10 + *va_arg(ap, int *); break;
		case 's': { struct pair p = va_arg(ap, struct pair); s = s * 10 + p.x - p.y; break; }
		case 'c': s = s * 10 + (char)va_arg(ap, int); break;
		}
	}
	va_end(ap);
	/* the first one again, through the copy */
	if (f0[0] == 'i')
		s = s * 100 + va_arg(again, int);
	va_end(again);
	return s;
}

static int64_t
ten(int8_t a, int16_t b, int32_t c, int64_t d, uint8_t e, uint16_t f, uint32_t g,
    uint64_t h, int32_t i, int64_t j)
{
	return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + (int64_t)g * 7 + (int64_t)h * 8 +
	    i * 9 + j * 10;
}

static int64_t
nine_then_more(int a, int b, int c, int d, int e, int f, int g, int h, int i, ...)
{
	va_list ap;
	int64_t s = a + b + c + d + e + f + g + h + i * 100;
	int extra;

	va_start(ap, i);
	extra = va_arg(ap, int);
	s += (int64_t)extra * 10000 + va_arg(ap, int64_t) * 1000000;
	va_end(ap);
	return s;
}

static struct pair
eleven(struct pair a, int b, int c, int d, int e, int f, int g, int h, int i,
    struct pair j, int k)
{
	struct pair r;

	j.x += 1000;
	r.x = a.x + b + c + d + e + f + g + h + i + j.x + k;
	r.y = a.y * j.y;
	return r;
}

/* a string literal and an array as variable arguments: each one address,
 * one slot, whatever its size */
static int64_t
after_strings(int n, ...)
{
	va_list ap;
	const char *s;
	const int32_t *a;
	int64_t r;

	va_start(ap, n);
	s = va_arg(ap, const char *);
	a = va_arg(ap, const int32_t *);
	r = (int64_t)strlen(s) * 1000 + a[2] * 10 + va_arg(ap, int);
	va_end(ap);
	return r;
}

const int ncheck = 13;

uint64_t
check(int k)
{
	int32_t v = 77;
	struct pair p = {9, 4}, q = {2, 3};

	switch (k) {
	case 0: return (uint64_t)sum(3, 1, 2, 3);
	case 1: return (uint64_t)sum(0);
	case 2: return (uint64_t)sum(4, -1, -2, -3, 100);
	case 3: return (uint64_t)fmt("iil", 1, 2, 3000000000LL);
	case 4: return (uint64_t)fmt("pc", &v, (char)-3);
	case 5: return (uint64_t)fmt("is", 7, p);
	case 6: return (uint64_t)ten(-1, -2, -3, -4, 5, 6, 7, 8, 9, 10);
	case 7: return (uint64_t)ten(127, 32767, 2147483647, -1, 255, 65535, 4294967295u, 1, -9, -10);
	case 8: return (uint64_t)nine_then_more(1, 2, 3, 4, 5, 6, 7, 8, 9, 3, (int64_t)42);
	case 9: { struct pair r = eleven(p, 1, 2, 3, 4, 5, 6, 7, 8, q, 10); return (uint64_t)(r.x * 1000 + r.y); }
	case 10: eleven(p, 1, 2, 3, 4, 5, 6, 7, 8, q, 10); return (uint64_t)(q.x * 10 + p.x);
	case 11: return (uint64_t)(sum(2, sum(2, 5, 6), sum(1, 7)) + ten(1, 1, 1, 1, 1, 1, 1, 1, 1, sum(1, 2)));
	case 12: { int32_t arr[5] = {1, 2, 3, 4, 5}; return (uint64_t)after_strings(0, "a string longer than eight", arr, 7); }
	}
	return 0;
}
