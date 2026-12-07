/* x144diff.c - the cases of :ext144, the x87's layout with a 128-bit significand, from GNU MPFR.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Writes, as Lisp (x144cases.lisp, loaded before x144diff.lisp), random
 * operations on :ext144 bit patterns (src/core/float.lisp) with the result
 * and the exception flags MPFR gives: an independent reference for the
 * primitives on the wide format, and for its rounding to the x87's
 * double extended format in its three precisions (:ext80, :ext80/p53,
 * :ext80/p24). [MPFR]
 *
 * The format: sign, a 15-bit biased exponent (bias 16383), a stored
 * integer bit and 127 fraction bits. Its exponents are IEEE's: biased
 * exponent 0 is 2^-16382, as exponent 1, and holds the denormals, so the
 * least normal value is 2^-16382 and the least denormal 2^-16509. An
 * operand may be a denormal, a pseudo-denormal (exponent 0, integer bit 1)
 * or an unnormal (integer bit 0 above exponent 0); MPFR reads each as its
 * value. A result is canonical.
 *
 * Each result is rounded once, MPFR's way (tests/core/extdiff.c): the
 * operation correctly rounded to the precision in an exponent range that
 * holds the format's least denormal and largest value, then
 * mpfr_check_range and mpfr_subnormalize; tininess after rounding.
 *
 * A case is 13 words: op, the precision of a conversion to :ext80 (0 64
 * bits, 1 53, 2 24), the rounding mode (the kit's code), a (sign and
 * exponent, the significand's high 64 bits, its low 64), b (the same), the
 * result (the same; an :ext80 one in the low two words) and the flags (the
 * kit's mask: invalid 1, divide-by-zero 2, overflow 4, underflow 8,
 * inexact 16). A NaN result is the kit's default NaN of the format.
 *
 * usage: x144diff CASES-PER-OP-PRECISION-AND-MODE SEED
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define MPFR_USE_INTMAX_T /* mpfr_set_sj, mpfr_get_sj */
#include <gmp.h>
#include <mpfr.h>

enum { ADD, SUB, MUL, DIV, SQRT, REM, RINT, FROM80, TO80, I2F, F2I, LT, NOPS };
static const char *const names[NOPS] = {"add", "sub", "mul", "div", "sqrt", "rem", "rint",
					"from-ext80", "to-ext80", "i2f", "f2i", "lt"};
/* the kit's codes 0, 2, 3, 4 (MPFR has no rounding to nearest, ties away, for every operation) */
static const int kit_modes[4] = {0, 2, 3, 4};
static const mpfr_rnd_t mpfr_modes[5] = {MPFR_RNDN, MPFR_RNDNA, MPFR_RNDZ, MPFR_RNDU, MPFR_RNDD};

/* a format's rounding: precision, MPFR's emin (the least denormal 2^(emin-1)) and emax, and the
   exponent of the least normal value */
struct rnd { int p; mpfr_exp_t emin, emax; long enorm; };
static const struct rnd w144 = {128, -16508, 16384, -16382};
static const struct rnd x64 = {64, -16444, 16384, -16382};
static const struct rnd x53 = {53, -16433, 16384, -16382};
static const struct rnd x24 = {24, -16404, 16384, -16382};

static uint64_t state;
static uint64_t rnd(void)
{
	state ^= state << 13;
	state ^= state >> 7;
	state ^= state << 17;
	return state;
}

struct x144 { uint64_t se, hi, lo; }; /* se: sign and exponent, 16 bits; hi, lo: the significand */

/* a random wide bit pattern from one of the interesting classes */
static struct x144 gen(void)
{
	uint64_t sign = rnd() & 1, hi = rnd() | (uint64_t)1 << 63, lo = rnd(), e;
	switch (rnd() % 15) {
	case 0: e = 0, hi = lo = 0; break;                                  /* zero */
	case 1: e = 0x7FFF, hi = (uint64_t)1 << 63, lo = 0; break;          /* infinity */
	case 2: e = 0, hi &= ~((uint64_t)1 << 63); hi |= hi == 0; break;    /* denormal */
	case 3: e = 0; break;                                               /* pseudo-denormal */
	case 4: e = 1 + rnd() % 140; break;                                 /* near underflow */
	case 5: e = 0x7FFE - rnd() % 3; break;                              /* near overflow */
	case 6: e = 0x3FFF - 2 + rnd() % 5; break;                          /* near 1 */
	case 7: e = 1 + rnd() % 0x7FFE, hi >>= 1 + rnd() % 40; break;       /* an unnormal */
	case 8: e = 0x3FFF + rnd() % 130, lo &= ~(uint64_t)0 << (rnd() % 64); break;  /* integers */
	case 9: e = 0x3FFF - 30 + rnd() % 60, lo = 0, hi &= ~(uint64_t)0 << 20; break; /* short */
	case 10: e = 0x3FFF + 64 + rnd() % 66, hi |= 1; break;              /* past 2^64 */
	case 11: e = 0x3FFF - 64 + rnd() % 128, lo &= ~(uint64_t)0 << 40; break;
	default: e = 0x3FFF - 200 + rnd() % 400; break;
	}
	return (struct x144){sign << 15 | e, hi, lo};
}

/* B near A: the same exponent or one apart (cancellation, ties) */
static struct x144 near(struct x144 a)
{
	uint64_t e = a.se & 0x7FFF;
	if (e == 0 || e >= 0x7FFE) return gen();
	e += (rnd() % 3) - 1;
	uint64_t lo = a.lo ^ (rnd() & ((1u << (rnd() % 20)) - 1)), hi = a.hi;
	if (rnd() % 4 == 0) hi ^= rnd() & 0xFF, lo = rnd();
	return (struct x144){(rnd() & 1) << 15 | e, hi | (uint64_t)1 << 63, lo};
}

/* the value of A (a significand of BITS bits, 128 or 64 for an :ext80 in lo), exactly */
static void get(mpfr_t r, struct x144 a, int bits)
{
	int sign = a.se >> 15 & 1;
	long e = a.se & 0x7FFF;
	mpz_t z;
	if (e == 0x7FFF) {
		mpfr_set_inf(r, sign ? -1 : 1);
		return;
	}
	mpz_init_set_ui(z, bits == 128 ? a.hi : 0);
	mpz_mul_2exp(z, z, 64);
	mpz_add_ui(z, z, a.lo);
	if (mpz_sgn(z) == 0) mpfr_set_zero(r, sign ? -1 : 1);
	else {
		mpfr_set_z_2exp(r, z, (e ? e : 1) - 16383 - (bits - 1), MPFR_RNDN);
		if (sign) mpfr_neg(r, r, MPFR_RNDN);
	}
	mpz_clear(z);
}

/* the canonical encoding of the value R with a significand of BITS bits (128 :ext144, 64 :ext80 in
   lo); a NaN: the kit's default NaN */
static struct x144 put(mpfr_t r, int bits)
{
	uint64_t sign = mpfr_signbit(r) ? 1 : 0;
	if (mpfr_nan_p(r)) return bits == 128 ? (struct x144){0x7FFF, (uint64_t)3 << 62, 0}
					      : (struct x144){0x7FFF, 0, (uint64_t)3 << 62};
	if (mpfr_inf_p(r)) return bits == 128 ? (struct x144){sign << 15 | 0x7FFF, (uint64_t)1 << 63, 0}
					      : (struct x144){sign << 15 | 0x7FFF, 0, (uint64_t)1 << 63};
	if (mpfr_zero_p(r)) return (struct x144){sign << 15, 0, 0};
	mpfr_t t;
	mpz_t z;
	mpfr_init2(t, 200);
	mpz_init(z);
	long e = mpfr_get_exp(r) - 1; /* the leading bit's */
	long b = e >= -16382 ? e + 16383 : 0;
	mpfr_abs(t, r, MPFR_RNDN);
	mpfr_mul_2si(t, t, (bits - 1) - (b ? e : -16382), MPFR_RNDN);
	mpfr_get_z(z, t, MPFR_RNDN);
	struct x144 out = {sign << 15 | (uint64_t)b, 0, 0};
	mpz_t lo;
	mpz_init(lo);
	mpz_tdiv_r_2exp(lo, z, 64);
	out.lo = mpz_get_ui(lo);
	mpz_tdiv_q_2exp(z, z, 64);
	out.hi = mpz_get_ui(z);
	mpz_clears(lo, z, (mpz_ptr)0);
	mpfr_clear(t);
	return out;
}

/* one operation: r = op(a, b), into a variable of precision p (the exponent range set by the
   caller); MPFR's ternary value */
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

/* R rounded to RD (MPFR's rounding of one operation, with subnormals), its flags in the kit's mask */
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

static void words(struct x144 x) { printf(" %llu %llu %llu", (unsigned long long)x.se, (unsigned long long)x.hi,
					  (unsigned long long)x.lo); }

int main(int argc, char **argv)
{
	int n = argc > 1 ? atoi(argv[1]) : 50;
	state = argc > 2 ? strtoull(argv[2], 0, 0) : 1;
	if (state == 0) state = 1;
	/* the precisions each operation is checked in: the conversion to :ext80 in three */
	static const int precs[NOPS] = {1, 1, 1, 1, 1, 1, 1, 1, 3, 1, 1, 1};
	int ncases = 0;
	for (int op = 0; op < NOPS; op++) ncases += n * precs[op] * 4;
	printf(";; generated by tests/core/x144diff.c (%d cases, seed %s) with MPFR %s: see there\n",
	       ncases, argc > 2 ? argv[2] : "1", mpfr_get_version());
	printf("(in-package :core)\n(defconstant +x144-ncases+ %d)\n", ncases);
	printf("(defparameter *x144-cases* (make-array %d :element-type '(unsigned-byte 64) :initial-element 0))\n",
	       ncases * 13);
	printf("(declaim (type (simple-array (unsigned-byte 64) (%d)) *x144-cases*))\n", ncases * 13);
	printf("(defun x144-case (c words)\n  (let ((i (* c 13)))\n"
	       "    (dolist (w words) (setf (aref *x144-cases* i) w) (setq i (+ i 1)))))\n");
	printf(";; the operations:");
	for (int op = 0; op < NOPS; op++) printf(" %s", names[op]);
	printf("\n");

	mpfr_t a, b, r, s;
	mpfr_inits2(300, a, b, s, (mpfr_ptr)0);
	mpfr_init2(r, 128);
	int c = 0;
	for (int op = 0; op < NOPS; op++)
		for (int pi = 0; pi < precs[op]; pi++)
			for (int mi = 0; mi < 4; mi++)
				for (int i = 0; i < n; i++, c++) {
					int kit = kit_modes[mi];
					mpfr_rnd_t m = mpfr_modes[kit];
					struct x144 xa = gen(), xb = rnd() % 3 == 0 ? near(xa) : gen(), res = {0, 0, 0};
					int flags = 0;
					mpfr_set_prec(r, 128);
					if (op == FROM80) {
						/* an :ext80 operand in a's low word: a zero, an infinity, a denormal, a
						   pseudo-denormal or a finite value */
						uint64_t sg = rnd() & 1, mm = rnd() | (uint64_t)1 << 63, e;
						switch (rnd() % 6) {
						case 0: e = 0, mm = 0; break;
						case 1: e = 0x7FFF, mm = (uint64_t)1 << 63; break;
						case 2: e = 0, mm &= ~((uint64_t)1 << 63); mm |= mm == 0; break;
						case 3: e = 0; break;
						default: e = 1 + rnd() % 0x7FFE; break;
						}
						xa = (struct x144){sg << 15 | e, 0, mm};
						get(a, xa, 64);
						flags = round_op(op, r, a, a, m, &w144);
						res = put(r, 128);
					} else if (op == TO80) {
						const struct rnd *rd = pi == 0 ? &x64 : pi == 1 ? &x53 : &x24;
						get(a, xa, 128);
						mpfr_set_prec(r, rd->p);
						flags = round_op(op, r, a, a, m, rd);
						res = put(r, 64);
					} else if (op == I2F) {
						int64_t v = (int64_t)rnd() >> (rnd() % 64);
						xa = (struct x144){0, 0, (uint64_t)v};
						mpfr_set_sj(a, v, MPFR_RNDN);
						flags = round_op(op, r, a, a, m, &w144);
						res = put(r, 128);
					} else if (op == F2I) {
						/* to a 32-bit integer in the mode, saturated; invalid outside */
						get(a, xa, 128);
						if (mpfr_inf_p(a)) {
							res.lo = (uint64_t)(mpfr_signbit(a) ? INT32_MIN : INT32_MAX);
							flags = 1;
						} else {
							int t = mpfr_rint(s, a, m);
							if (mpfr_cmp_si(s, INT32_MIN) < 0) res.lo = (uint64_t)(int64_t)INT32_MIN, flags = 1;
							else if (mpfr_cmp_si(s, INT32_MAX) > 0) res.lo = INT32_MAX, flags = 1;
							else res.lo = (uint64_t)mpfr_get_sj(s, MPFR_RNDN), flags = t ? 16 : 0;
						}
						res.lo &= 0xFFFFFFFF;
					} else if (op == LT) {
						get(a, xa, 128);
						get(b, xb, 128);
						res.lo = mpfr_less_p(a, b) ? 1 : 0;
						flags = 0;
					} else {
						get(a, xa, 128);
						get(b, xb, 128);
						flags = round_op(op, r, a, b, m, &w144);
						res = put(r, 128);
					}
					printf("(x144-case %d '(%d %d %d", c, op, pi, kit);
					words(xa);
					words(xb);
					words(res);
					printf(" %d))\n", flags);
				}
	return 0;
}
