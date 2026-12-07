/* SPDX-License-Identifier: GPL-3.0-or-later */
/* What ctil's C for a kit takes of GNU C and <math.h> beyond C99's core:
 * the quiet comparisons (a NaN unordered, each operand worked out once, a
 * float with a double compared as doubles) and the byte swaps. check(k) is
 * one answer each (tests/xcc/runfile.lisp, driver.c). */
#include <math.h>
#include <stdint.h>

static int calls;

static double
once(double v)
{
	calls++;
	return v;
}

/* f(x, y) for the pairs (2, 1), (1, 2), (1, 1), (NaN, 1), (1, NaN), (NaN,
 * NaN), a bit each from the lowest */
#define PAIRS(f)                                                                                   \
	((uint64_t)f(two, one) | (uint64_t)f(one, two) << 1 | (uint64_t)f(one, one) << 2 |       \
	 (uint64_t)f(nan, one) << 3 | (uint64_t)f(one, nan) << 4 | (uint64_t)f(nan, nan) << 5)

uint64_t
check(int k)
{
	double one = 1.0, two = 2.0, nan = NAN;
	float fone = 1.5f, ftwo = 2.5f, fnan = NAN;
	uint64_t r;

	switch (k) {
	case 0:
		return PAIRS(isgreater);
	case 1:
		return PAIRS(isgreaterequal);
	case 2:
		return PAIRS(isless);
	case 3:
		return PAIRS(islessequal);
	case 4:
		return PAIRS(islessgreater);
	case 5:
		return PAIRS(isunordered);
	case 6:
		/* floats; 0.1f is above 0.1 once a double */
		return (uint64_t)isless(fone, ftwo) | (uint64_t)isless(fnan, fone) << 1 |
		       (uint64_t)isgreater(0.1f, 0.1) << 2 | (uint64_t)isless(0.1f, 0.1) << 3 |
		       (uint64_t)isunordered(fnan, 0.0) << 4;
	case 7:
		calls = 0;
		r = (uint64_t)islessgreater(once(1), once(2));
		r |= (uint64_t)isunordered(once(nan), once(3)) << 1;
		r |= (uint64_t)isgreaterequal(once(3), once(3)) << 2;
		return r << 8 | (uint64_t)calls;
	case 8:
		return __builtin_bswap16(0x1234);
	case 9:
		return __builtin_bswap32(0x12345678u);
	case 10:
		return __builtin_bswap64(0x0123456789ABCDEFull);
	case 11:
		/* the argument is an unsigned short: its high bits go */
		return __builtin_bswap16((unsigned short)0xABCD1234u);
	case 12:
		return __builtin_bswap32(0x80000001u) ^ __builtin_bswap64(0x8000000000000001ull);
	}
	return 0;
}

const int ncheck = 13;
