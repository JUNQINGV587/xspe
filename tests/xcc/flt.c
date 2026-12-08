/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's float and double: arithmetic, comparisons (a NaN unordered),
 * conversions both ways, tests, increments, static initialisers, and floating
 * arguments, results and members. check(k) is one answer each, the bits of
 * a result where it is floating (tests/xcc/runfile.lisp, driver.c); no NaN's bits
 * are printed, which C leaves open (src/isa/cbc/README.md fixes them). */
#include <stdarg.h>
#include <stdint.h>

struct vec {
	double x, y;
	float w;
};

static const double third = 1.0 / 3;
static const float tenth = 0.1f;
static double table[] = {1.5, -2.25, 1e300, 4.0 / 3.0, (float)0.1, -(double)7, 3};
static float ftable[3] = {1, 2.5f, 1.0f / 3.0f};
static const struct vec unit = {1.0, -0.5, 2};

static uint64_t
bits(double v)
{
	union {
		double d;
		uint64_t u;
	} b;

	b.d = v;
	return b.u;
}

static uint32_t
fbits(float v)
{
	union {
		float f;
		uint32_t u;
	} b;

	b.f = v;
	return b.u;
}

static double
poly(double x, double a, double b, double c)
{
	return (a * x + b) * x + c;
}

static float
fmix(float a, int32_t i, double d)
{
	return a * (float)i + (float)d;
}

static double
dsum(int n, ...)
{
	va_list ap;
	double s = 0;

	va_start(ap, n);
	while (n-- > 0)
		s += va_arg(ap, double);
	va_end(ap);
	return s;
}

static double
nine(double a, double b, double c, double d, double e, double f, double g, double h,
    double i)
{
	return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8 + i * 9;
}

static struct vec
scale(struct vec v, double k)
{
	v.x *= k;
	v.y *= k;
	v.w *= (float)k;
	return v;
}

static double
zero(void)
{
	return 0.0;
}

const int ncheck = 30;

uint64_t
check(int k)
{
	double z = zero(), nan = z / z, inf = 1 / z, d = 2.5;
	float f = 0.75f;
	int32_t i = -7;
	uint32_t u = 4000000000u;
	uint64_t big = 0xFFFFFFFFFFFFF000ull;
	struct vec v = {3, 4, 0.5f};

	switch (k) {
	case 0: return bits(d * d - 1.0 / 8);
	case 1: return fbits(f * f + 1);
	case 2: return bits(poly(2.0, 1.5, -3, 0.25));
	case 3: return bits((double)i / 2 + u);
	case 4: return (uint64_t)(int64_t)(d * -3);
	case 5: return (uint64_t)(uint32_t)(3e9 + 0.75);
	case 6: return bits((double)big) ^ (uint64_t)(double)(big >> 1);
	case 7: return fbits((float)third) + bits((double)tenth);
	case 8: return (uint64_t)((nan == nan) + (nan != nan) * 10 + (nan < 1) * 100 + (1 <= nan) * 1000 +
	    (z == -z) * 10000 + (inf > 1e308) * 100000);
	case 9: return (uint64_t)(!z + !nan * 10 + !-z * 100 + (nan ? 1000 : 0) + (-z ? 10000 : 0));
	case 10: return (uint64_t)((z && 1) + (nan && 1) * 10 + (z || inf) * 100);
	case 11: return bits(-z) + bits(-d);
	case 12: { double x = 0.5; x++; ++x; x--; return bits(x + 0.125); }
	case 13: { float g = -1.5f; g++; g += 0.25f; return fbits(g); }
	case 14: { int32_t n = 10; n += 2.9; n *= 1.5; return (uint64_t)n; }
	case 15: return bits(table[0] + table[1] + table[3] + table[4] + table[5] + table[6]) ^ bits(table[2]);
	case 16: return fbits(ftable[0] + ftable[1] + ftable[2]);
	case 17: return bits(unit.x + unit.y + unit.w);
	case 18: return fbits(fmix(1.5f, -3, 0.25));
	case 19: return bits(dsum(4, 1.0, 2.5, (double)f, (double)(float)0.1));
	case 20: return bits(dsum(2, f, 3.0f));
	case 21: return bits(nine(1, 2, 3, 4, 5, 6, 7, 8, 9.5));
	case 22: v = scale(v, -2); return bits(v.x * 100 + v.y) + fbits(v.w);
	case 23: return (uint64_t)((i < 0.5) + (u > 3.9e9) * 10 + (f == 0.75) * 100 + (d >= 2.5f) * 1000);
	case 24: return (uint64_t)(int64_t)(-0.9) + (uint64_t)(int64_t)1e18 + (uint64_t)(uint8_t)200.7;
	case 25: return bits(1 / inf) + bits(-1 / z);
	case 26: return bits((double)(int64_t)-9000000000000000001 / 3);
	case 27: { double acc = 1; int n; for (n = 0; n < 20; n++) acc = acc * 1.1 + n; return bits(acc); }
	case 28: { float acc = 0; int n; for (n = 1; n <= 100; n++) acc += 1.0f / n; return fbits(acc); }
	case 29: return bits(d > 2 ? d : -d) + (uint64_t)(f < 0 ? 1 : 2);
	}
	return 0;
}
