/* extdiff.c - the 680x0 extended format's cases from GNU MPFR.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Writes, as Lisp (extcases.lisp, loaded before extdiff.lisp), random
 * operations on :ext68k bit patterns (src/core/float.lisp) with the result
 * and the exception flags MPFR gives: an independent reference for the
 * primitives on the 680x0's extended format, and on its rounding to
 * single and double precision (:ext68k/24, :ext68k/53). [MPFR]
 *
 * The format (M68000PM 1.6.2): sign, a 15-bit biased exponent (bias
 * 16383), a stored integer bit and 63 fraction bits. Its value is
 * j.f * 2^(e - 16383) for every e below $7FFF: exponent 0 is 2^-16383, not
 * 2^-16382, and its integer bit may be 1. So the least normal value is
 * 2^-16383 and the least denormal 2^-16446. An operand may be a denormal,
 * an unnormal (integer bit 0 above exponent 0) or have exponent 0 and the
 * integer bit 1; MPFR reads each as its value. A result is written in the
 * canonical encoding (integer bit 1 where the exponent allows).
 *
 * Each result is rounded once, MPFR's way: the operation correctly rounded
 * to the precision p in an exponent range that has the format's least
 * denormal and largest value (mpfr_set_emin, mpfr_set_emax), then
 * mpfr_check_range and mpfr_subnormalize. Rounding to single or double
 * precision has binary32's or binary64's exponent range (Motorola's
 * M68040 FPSP, round.S: sgl_thresh, dbl_thresh). Tininess is after
 * rounding: the result rounded to p with an unbounded exponent below the
 * least normal; underflow is tiny and inexact (IEEE 754-2019, 7.5).
 *
 * A case is 10 words: op, precision (0 extended, 1 single, 2 double, 3
 * single in the extended exponent range),
 * rounding mode (the kit's code), a (high 16 bits, low 64), b (the same),
 * the result (the same) and the flags (the kit's mask: invalid 1,
 * divide-by-zero 2, overflow 4, underflow 8, inexact 16; 255 unchecked). A
 * NaN result is the kit's default NaN of the format.
 *
 * usage: extdiff CASES-PER-OP-PRECISION-AND-MODE SEED
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define MPFR_USE_INTMAX_T /* mpfr_set_uj_2exp, mpfr_get_uj */
#include <gmp.h>
#include <mpfr.h>

enum { ADD, SUB, MUL, DIV, SQRT, REM, RINT, FROMD, TOD, TOS, I2F, F2I, LT, NOPS };
static const char *const names[NOPS] = {"add", "sub", "mul", "div", "sqrt", "rem", "rint",
					"from-f64", "to-f64", "to-f32", "i2f", "f2i", "lt"};
/* the kit's codes 0, 2, 3, 4 (MPFR has no rounding to nearest, ties away, for every operation) */
static const int kit_modes[4] = {0, 2, 3, 4};
static const mpfr_rnd_t mpfr_modes[5] = {MPFR_RNDN, MPFR_RNDNA, MPFR_RNDZ, MPFR_RNDU, MPFR_RNDD};

/* a format's rounding: precision, MPFR's emin (the least denormal 2^(emin-1)) and emax,
   and the exponent of the least normal value */
struct rnd { int p; mpfr_exp_t emin, emax; long enorm; };
static const struct rnd ext = {64, -16445, 16384, -16383};
static const struct rnd sgl = {24, -148, 128, -126};
static const struct rnd dbl = {53, -1073, 1024, -1022};
/* single precision in the extended exponent range (:ext68k/sgl, FSGLMUL and FSGLDIV) */
static const struct rnd sgx = {24, -16405, 16384, -16383};

static uint64_t state;
static uint64_t rnd(void)
{
	state ^= state << 13;
	state ^= state >> 7;
	state ^= state << 17;
	return state;
}

struct x80 { uint64_t hi, lo; }; /* hi: sign and exponent, 16 bits */

/* a random extended bit pattern from one of the interesting classes */
static struct x80 gen(void)
{
	uint64_t sign = rnd() & 1, m = rnd() | (uint64_t)1 << 63, e;
	switch (rnd() % 14) {
	case 0: e = 0, m = 0; break;                                      /* zero */
	case 1: e = 0x7FFF, m = 0; break;                                 /* infinity */
	case 2: e = 0, m &= ~((uint64_t)1 << 63); m |= m == 0; break;     /* denormal */
	case 3: e = 0; break;                                             /* exponent 0, integer bit 1 */
	case 4: e = 1 + rnd() % 70; break;                                /* near underflow */
	case 5: e = 0x7FFE - rnd() % 3; break;                            /* near overflow */
	case 6: e = 0x3FFF - 2 + rnd() % 5; break;                        /* near 1 */
	case 7: e = 1 + rnd() % 0x7FFE, m >>= 1 + rnd() % 40; break;      /* an unnormal */
	case 8: e = 0x3FFF + rnd() % 64, m &= ~(uint64_t)0 << (rnd() % 64); m |= (uint64_t)1 << 63; break;
	case 9: e = 0x3FFF - 30 + rnd() % 60, m = (uint64_t)1 << 63 | (rnd() & 0xFFFF) << 20; break;  /* short */
	case 10: e = 0x3F80 + rnd() % 0x100; break;                       /* single's range */
	case 11: e = 0x3C00 + rnd() % 0x800; break;                       /* double's range */
	default: e = 0x3FFF - 200 + rnd() % 400; break;
	}
	return (struct x80){sign << 15 | e, m};
}

/* B near A: the same exponent or one apart (cancellation, ties) */
static struct x80 near(struct x80 a)
{
	uint64_t e = a.hi & 0x7FFF;
	if (e == 0 || e >= 0x7FFE) return gen();
	e += (rnd() % 3) - 1;
	uint64_t m = a.lo ^ (rnd() & ((1u << (rnd() % 20)) - 1));
	return (struct x80){(rnd() & 1) << 15 | e, m | (uint64_t)1 << 63};
}

/* the value of A, exactly */
static void get(mpfr_t r, struct x80 a)
{
	int sign = a.hi >> 15 & 1;
	long e = a.hi & 0x7FFF;
	if (e == 0x7FFF) mpfr_set_inf(r, sign ? -1 : 1);
	else if (a.lo == 0) mpfr_set_zero(r, sign ? -1 : 1);
	else {
		mpfr_set_uj_2exp(r, a.lo, e - 16383 - 63, MPFR_RNDN);
		if (sign) mpfr_neg(r, r, MPFR_RNDN);
	}
}

/* the canonical extended encoding of the value R (a NaN: the kit's default NaN) */
static struct x80 put(mpfr_t r)
{
	uint64_t sign = mpfr_signbit(r) ? 1 : 0;
	if (mpfr_nan_p(r)) return (struct x80){0x7FFF, (uint64_t)3 << 62};
	if (mpfr_inf_p(r)) return (struct x80){sign << 15 | 0x7FFF, 0};
	if (mpfr_zero_p(r)) return (struct x80){sign << 15, 0};
	mpfr_t t;
	mpfr_init2(t, 128);
	long e = mpfr_get_exp(r) - 1; /* the leading bit's */
	long b = e >= -16383 ? e + 16383 : 0;
	mpfr_abs(t, r, MPFR_RNDN);
	mpfr_mul_2si(t, t, 63 - (b - 16383), MPFR_RNDN);
	uint64_t m = mpfr_get_uj(t, MPFR_RNDN);
	mpfr_clear(t);
	return (struct x80){sign << 15 | (uint64_t)b, m};
}

static uint64_t put_ieee(mpfr_t r, int w)
{
	int we = w == 32 ? 8 : 11, wm = w == 32 ? 23 : 52;
	long bias = (1L << (we - 1)) - 1;
	uint64_t sign = mpfr_signbit(r) ? 1 : 0, top = (1u << we) - 1;
	if (mpfr_nan_p(r)) return top << wm | (uint64_t)1 << (wm - 1);
	if (mpfr_inf_p(r)) return sign << (we + wm) | top << wm;
	if (mpfr_zero_p(r)) return sign << (we + wm);
	mpfr_t t;
	mpfr_init2(t, 128);
	long e = mpfr_get_exp(r) - 1, b = e >= 1 - bias ? e + bias : 0;
	mpfr_abs(t, r, MPFR_RNDN);
	mpfr_mul_2si(t, t, wm - (b == 0 ? 1 - bias : e), MPFR_RNDN);
	uint64_t m = mpfr_get_uj(t, MPFR_RNDN);
	mpfr_clear(t);
	return sign << (we + wm) | (b == 0 ? m : ((uint64_t)b << wm | (m & (((uint64_t)1 << wm) - 1))));
}

static void get_ieee(mpfr_t r, uint64_t x, int w)
{
	int we = w == 32 ? 8 : 11, wm = w == 32 ? 23 : 52;
	long bias = (1L << (we - 1)) - 1, b = x >> wm & ((1u << we) - 1);
	uint64_t f = x & (((uint64_t)1 << wm) - 1);
	int sign = x >> (we + wm) & 1;
	if (b == (1L << we) - 1) mpfr_set_inf(r, sign ? -1 : 1);
	else if (b == 0 && f == 0) mpfr_set_zero(r, sign ? -1 : 1);
	else {
		mpfr_set_uj_2exp(r, b ? f | (uint64_t)1 << wm : f, (b ? b : 1) - bias - wm, MPFR_RNDN);
		if (sign) mpfr_neg(r, r, MPFR_RNDN);
	}
}

/* one operation: r = op(a, b), into a variable of precision p (the
   exponent range set by the caller); MPFR's ternary value */
static int apply(int op, mpfr_t r, mpfr_t a, mpfr_t b, mpfr_rnd_t m)
{
	switch (op) {
	case ADD: return mpfr_add(r, a, b, m);
	case SUB: return mpfr_sub(r, a, b, m);
	case MUL: return mpfr_mul(r, a, b, m);
	case DIV: return mpfr_div(r, a, b, m);
	case SQRT: return mpfr_sqrt(r, a, m);
	case REM: return mpfr_remainder(r, a, b, m);
	case RINT: return mpfr_rint(r, a, m);
	default: return mpfr_set(r, a, m); /* conversions: a is the operand's value */
	}
}

/* R rounded to RD (MPFR's rounding of one operation, with subnormals), its
   flags in the kit's mask. A, B the operands' values */
static int round_op(int op, mpfr_t r, mpfr_t a, mpfr_t b, mpfr_rnd_t m, const struct rnd *rd)
{
	mpfr_t wide;
	mpfr_init2(wide, rd->p);
	/* tininess after rounding: rounded to p with an unbounded exponent */
	mpfr_set_emin(mpfr_get_emin_min());
	mpfr_set_emax(mpfr_get_emax_max());
	apply(op, wide, a, b, m);
	int tiny = mpfr_regular_p(wide) && mpfr_get_exp(wide) - 1 < rd->enorm;
	mpfr_clear(wide);

	mpfr_set_emin(rd->emin);
	mpfr_set_emax(rd->emax);
	mpfr_clear_flags();
	int t = apply(op, r, a, b, m);
	t = mpfr_check_range(r, t, m);
	t = mpfr_subnormalize(r, t, m);
	int flags = 0;
	if (mpfr_nanflag_p()) flags |= 1;
	if (mpfr_divby0_p()) flags |= 2;
	if (mpfr_overflow_p()) flags |= 4 | 16;
	if (t != 0) flags |= 16;
	if (tiny && t != 0) flags |= 8;
	mpfr_set_emin(mpfr_get_emin_min());
	mpfr_set_emax(mpfr_get_emax_max());
	return flags;
}

static void word(uint64_t w, int last) { printf(last ? "%llu" : "%llu ", (unsigned long long)w); }

int main(int argc, char **argv)
{
	int n = argc > 1 ? atoi(argv[1]) : 50;
	state = argc > 2 ? strtoull(argv[2], 0, 0) : 1;
	if (state == 0) state = 1;
	/* the operations and the precisions each is checked in */
	static const int precs[NOPS] = {4, 4, 4, 4, 4, 1, 1, 3, 1, 1, 3, 1, 1};
	int ncases = 0;
	for (int op = 0; op < NOPS; op++) ncases += n * precs[op] * 4;
	printf(";; generated by tests/core/extdiff.c (%d cases, seed %s) with MPFR %s: see there\n",
	       ncases, argc > 2 ? argv[2] : "1", mpfr_get_version());
	printf("(in-package :core)\n(defconstant +ext-ncases+ %d)\n", ncases);
	printf("(defparameter *ext-cases* (make-array %d :element-type '(unsigned-byte 64) :initial-element 0))\n",
	       ncases * 10);
	printf("(declaim (type (simple-array (unsigned-byte 64) (%d)) *ext-cases*))\n", ncases * 10);
	printf("(defun ext-case (c words)\n  (let ((i (* c 10)))\n"
	       "    (dolist (w words) (setf (aref *ext-cases* i) w) (setq i (+ i 1)))))\n");
	printf(";; the operations:");
	for (int op = 0; op < NOPS; op++) printf(" %s", names[op]);
	printf("\n");

	mpfr_t a, b, r, s, d;
	mpfr_inits2(160, a, b, s, d, (mpfr_ptr)0);
	mpfr_init2(r, 64);
	int c = 0;
	for (int op = 0; op < NOPS; op++)
		for (int pi = 0; pi < precs[op]; pi++)
			for (int mi = 0; mi < 4; mi++)
				for (int i = 0; i < n; i++, c++) {
					const struct rnd *rd = pi == 0 ? &ext : pi == 1 ? &sgl : pi == 2 ? &dbl : &sgx;
					int kit = kit_modes[mi];
					mpfr_rnd_t m = mpfr_modes[kit];
					struct x80 xa = gen(), xb = rnd() % 3 == 0 ? near(xa) : gen(), res = {0, 0};
					int flags = 0;
					mpfr_set_prec(r, rd->p);
					if (op == FROMD) {
						/* an f64 operand, in a's low word: a zero, an infinity, a
						   subnormal or a finite value (no NaNs) */
						uint64_t x = rnd(), k = rnd() % 8;
						if (k == 0) x &= (uint64_t)1 << 63;
						else if (k == 1) x = (x & (uint64_t)1 << 63) | (uint64_t)0x7FF << 52;
						else if (k == 2) x &= ~((uint64_t)0x7FF << 52);
						else if ((x >> 52 & 0x7FF) == 0x7FF) x ^= (uint64_t)1 << 62;
						xa = (struct x80){0, x};
						get_ieee(a, x, 64);
						flags = round_op(op, r, a, a, m, rd);
						res = put(r);
					} else if (op == I2F) {
						int64_t v = (int64_t)rnd() >> (rnd() % 64);
						xa = (struct x80){0, (uint64_t)v};
						mpfr_set_sj(a, v, MPFR_RNDN);
						flags = round_op(op, r, a, a, m, rd);
						res = put(r);
					} else if (op == TOD || op == TOS) {
						int w = op == TOD ? 64 : 32;
						get(a, xa);
						mpfr_set_prec(r, w == 64 ? 53 : 24);
						flags = round_op(op, r, a, a, m, w == 64 ? &dbl : &sgl);
						res = (struct x80){0, put_ieee(r, w)};
					} else if (op == F2I) {
						/* to a 32-bit integer in the mode, saturated; invalid outside */
						get(a, xa);
						if (mpfr_inf_p(a)) {
							res.lo = (uint64_t)(mpfr_signbit(a) ? INT32_MIN : INT32_MAX);
							flags = 1;
						} else {
							mpfr_set_prec(s, 160);
							int t = mpfr_rint(s, a, m);
							if (mpfr_cmp_si(s, INT32_MIN) < 0) res.lo = (uint64_t)(int64_t)INT32_MIN, flags = 1;
							else if (mpfr_cmp_si(s, INT32_MAX) > 0) res.lo = INT32_MAX, flags = 1;
							else res.lo = (uint64_t)mpfr_get_sj(s, MPFR_RNDN), flags = t ? 16 : 0;
						}
						res.lo &= 0xFFFFFFFF;
					} else if (op == LT) {
						get(a, xa), get(b, xb);
						res.lo = mpfr_less_p(a, b) ? 1 : 0;
						flags = 255;
					} else {
						get(a, xa), get(b, xb);
						flags = round_op(op, r, a, b, m, rd);
						res = put(r);
					}
					printf("(ext-case %d '(", c);
					word(op, 0), word(pi, 0), word(kit, 0), word(xa.hi, 0), word(xa.lo, 0);
					word(xb.hi, 0), word(xb.lo, 0), word(res.hi, 0), word(res.lo, 0), word(flags, 1);
					printf("))\n");
				}
	mpfr_clears(a, b, r, s, d, (mpfr_ptr)0);
	return 0;
}
