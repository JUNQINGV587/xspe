/* x87trans.c - the cases of i386_x87trans: the x87's transcendental results from GNU MPFR.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Writes, as Lisp (x87tcases.lisp, loaded before x87trans.lisp), random
 * operands of FSIN, FCOS, FPTAN, FPATAN, F2XM1, FYL2X and FYL2XP1 with the
 * result src/isa/x86/x87.lisp describes, made here independently with MPFR
 * [MPFR]: the function computed to 400 bits, its last operation rounded to
 * odd (toward zero, the last bit set when inexact: the side of every
 * 64-bit value and midpoint kept, [BOLDO08]), the steps before it to 1000
 * bits, then rounded once to the x87's double extended format (64 bits, its
 * exponent range and denormals) in the FCW's rounding control. So a result
 * near the operand (the sine of a tiny one) or near 1 (its cosine) rounds
 * by the side of the exact value, past what 400 bits hold. The trigonometric operand is reduced as the
 * x87 does, by the nearest multiple of pi/2 of the 66-bit Pi
 * (C90FDAA22168C234CH * 2^-66): the function of |x| - k (Pi - pi)/2. The
 * flags: PE always (every computed result), UE for a denormal or zero
 * result, OE for an overflow, DE for a denormal operand, C1 when the
 * result's magnitude is above the exact one's.
 *
 * Every exception is masked; the precision control is random (it does not
 * apply). The operands are finite, not zero and inside the instruction's
 * range (|x| < 2^63; F2XM1 |x| <= 1; FYL2X x > 0 but 1, whose result is a
 * special one, tests/isa/i386/x87edge.lisp; FYL2XP1 x > -1), of
 * every size: tiny, denormal, near the multiples of Pi/2, near 1, powers of
 * 2, products that overflow or underflow.
 *
 * A case is 8 words: op (0 FSIN, 1 FCOS, 2 FPTAN, 3 FPATAN, 4 F2XM1,
 * 5 FYL2X, 6 FYL2XP1), the FCW, y and x (ST(1) and ST(0): the sign and
 * exponent, then the 64 bits), the result (the same), the flags (the FSW's
 * bits: IE 1, DE 2, ZE 4, OE 8, UE 16, PE 32, C1 512).
 *
 * usage: x87trans CASES-PER-OP-AND-MODE SEED
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#define MPFR_USE_INTMAX_T /* mpfr_get_uj */
#include <gmp.h>
#include <mpfr.h>

enum { SIN, COS, TAN, PATAN, XM1, YL2X, YL2XP1, NOPS };
static const char *const names[NOPS] = {"fsin", "fcos", "fptan", "fpatan", "f2xm1", "fyl2x", "fyl2xp1"};
static const mpfr_rnd_t rc_modes[4] = {MPFR_RNDN, MPFR_RNDD, MPFR_RNDU, MPFR_RNDZ};

static uint64_t state;
static uint64_t rnd(void)
{
	state ^= state << 13;
	state ^= state >> 7;
	state ^= state << 17;
	return state;
}

struct x80 { uint64_t se, m; };

static struct x80 mk(uint64_t sign, uint64_t e, uint64_t m) { return (struct x80){sign << 15 | e, m}; }

/* a finite nonzero value of magnitude class K, its exponent between LO and HI where it is chosen */
static struct x80 any(uint64_t lo, uint64_t hi)
{
	uint64_t m = rnd() | (uint64_t)1 << 63;
	switch (rnd() % 6) {
	case 0: m &= ~(uint64_t)0 << (rnd() % 64); m |= (uint64_t)1 << 63; break;  /* short */
	case 1: m = (uint64_t)1 << 63; break;                                        /* a power of 2 */
	default: break;
	}
	return mk(rnd() & 1, lo + rnd() % (hi - lo + 1), m);
}

static struct x80 denormal(void) { uint64_t m = rnd() >> (1 + rnd() % 63); return mk(rnd() & 1, 0, m | (m == 0)); }

static void get(mpfr_t r, struct x80 a)
{
	long e = (long)(a.se & 0x7FFF);
	mpfr_set_ui_2exp(r, (unsigned long)(a.m >> 32), 0, MPFR_RNDN);
	mpfr_mul_2ui(r, r, 32, MPFR_RNDN);
	mpfr_add_ui(r, r, (unsigned long)(a.m & 0xFFFFFFFF), MPFR_RNDN);
	mpfr_mul_2si(r, r, (e ? e : 1) - 16383 - 63, MPFR_RNDN);
	if (a.se >> 15) mpfr_neg(r, r, MPFR_RNDN);
}

/* the 66-bit Pi */
static mpfr_t P, PI;

/* OUT (400 bits) := F's ternary result T rounded to odd: toward zero (F rounded so), its last bit set when inexact */
static void odd(mpfr_t out, int t)
{
	if (t != 0 && mpfr_min_prec(out) < (mpfr_prec_t)mpfr_get_prec(out)) {
		if (mpfr_sgn(out) > 0) mpfr_nextabove(out);
		else mpfr_nextbelow(out);
	}
}

/* the function value of the operands, its last operation rounded to odd at 400 bits */
static void exact(int op, mpfr_t out, mpfr_t y, mpfr_t x)
{
	mpfr_t a, t, k;
	mpfr_inits2(1000, a, t, k, (mpfr_ptr)0);
	switch (op) {
	case SIN: case COS: case TAN:
		/* |x| reduced: k the nearest integer to |x| / (P/2); the function of |x| - k (P - pi)/2 */
		mpfr_abs(a, x, MPFR_RNDN);
		mpfr_div_2ui(t, P, 1, MPFR_RNDN);
		mpfr_div(k, a, t, MPFR_RNDN);
		mpfr_rint(k, k, MPFR_RNDN);
		mpfr_sub(t, P, PI, MPFR_RNDN);
		mpfr_mul(t, t, k, MPFR_RNDN);
		mpfr_div_2ui(t, t, 1, MPFR_RNDN);
		mpfr_sub(a, a, t, MPFR_RNDN);
		if (mpfr_signbit(x) && op != COS) mpfr_neg(a, a, MPFR_RNDN);
		if (op == SIN) odd(out, mpfr_sin(out, a, MPFR_RNDZ));
		else if (op == COS) odd(out, mpfr_cos(out, a, MPFR_RNDZ));
		else odd(out, mpfr_tan(out, a, MPFR_RNDZ));
		break;
	case PATAN: odd(out, mpfr_atan2(out, y, x, MPFR_RNDZ)); break;
	case XM1:
		/* 2^x - 1 exact where it is (x = +-1); 2^x past the cancellation, or expm1(x ln 2) for a tiny x */
		if (mpfr_get_exp(x) > -100) {
			mpfr_exp2(t, x, MPFR_RNDN);
			odd(out, mpfr_sub_ui(out, t, 1, MPFR_RNDZ));
		} else {
			mpfr_const_log2(k, MPFR_RNDN);
			mpfr_mul(t, x, k, MPFR_RNDN);
			odd(out, mpfr_expm1(out, t, MPFR_RNDZ));
		}
		break;
	case YL2X: mpfr_log2(t, x, MPFR_RNDN); odd(out, mpfr_mul(out, t, y, MPFR_RNDZ)); break;
	default:
		/* log2(1 + x), 1 + x exact where x is not tiny (so a power of 2 gives its exact logarithm) */
		if (mpfr_get_exp(x) > -900) {
			mpfr_add_ui(t, x, 1, MPFR_RNDN);
			mpfr_log2(t, t, MPFR_RNDN);
		} else {
			mpfr_log1p(t, x, MPFR_RNDN);
			mpfr_const_log2(k, MPFR_RNDN);
			mpfr_div(t, t, k, MPFR_RNDN);
		}
		odd(out, mpfr_mul(out, t, y, MPFR_RNDZ));
		break;
	}
	mpfr_clears(a, t, k, (mpfr_ptr)0);
}

/* V rounded once to the double extended format in M: its bits, its flags (OE, UE, C1; PE added by the caller) */
static struct x80 put(mpfr_t v, mpfr_rnd_t m, int *flags)
{
	mpfr_t r;
	mpfr_init2(r, 64);
	mpfr_set_emin(-16444);
	mpfr_set_emax(16384);
	mpfr_clear_flags();
	int t = mpfr_set(r, v, m);
	t = mpfr_check_range(r, t, m);
	t = mpfr_subnormalize(r, t, m);
	int ovf = mpfr_overflow_p();
	mpfr_set_emin(mpfr_get_emin_min());
	mpfr_set_emax(mpfr_get_emax_max());
	*flags = 0;
	if (ovf) *flags |= 8;
	if (mpfr_cmpabs(r, v) > 0) *flags |= 512;
	uint64_t sign = mpfr_signbit(r) ? 1 : 0;
	struct x80 out;
	if (mpfr_inf_p(r)) out = mk(sign, 0x7FFF, (uint64_t)1 << 63);
	else if (mpfr_zero_p(r)) out = mk(sign, 0, 0), *flags |= 16;
	else {
		long e = mpfr_get_exp(r) - 1; /* the leading bit's */
		long b = e >= -16382 ? e + 16383 : 0;
		mpfr_t s;
		mpz_t z;
		mpfr_init2(s, 64);
		mpz_init(z);
		mpfr_abs(s, r, MPFR_RNDN);
		mpfr_mul_2si(s, s, 63 - (b ? e : -16382), MPFR_RNDN);
		mpfr_get_z(z, s, MPFR_RNDN);
		uint64_t mm = (uint64_t)mpz_getlimbn(z, 0);
		out = mk(sign, (uint64_t)b, mm);
		if (b == 0) *flags |= 16;
		mpz_clear(z);
		mpfr_clear(s);
	}
	mpfr_clear(r);
	return out;
}

/* the operands of OP: x, and y for the two-operand ones */
static void operands(int op, struct x80 *y, struct x80 *x)
{
	uint64_t k = rnd() % 10;
	*y = mk(0, 0x3FFF, (uint64_t)1 << 63);
	switch (op) {
	case SIN: case COS: case TAN:
		if (k == 0) *x = any(1, 0x3FFF - 70);                     /* tiny */
		else if (k == 1) *x = denormal();
		else if (k == 2) *x = any(0x3FFF + 8, 0x3FFF + 62);        /* large */
		else if (k == 3) {
			/* near a multiple of Pi/2: the result near a zero of the function */
			mpfr_t t;
			mpfr_init2(t, 64);
			mpfr_mul_ui(t, P, 1 + rnd() % 100000, MPFR_RNDN);
			mpfr_div_2ui(t, t, 1, MPFR_RNDN);
			long e = mpfr_get_exp(t) - 1;
			mpfr_mul_2si(t, t, 63 - e, MPFR_RNDN);
			*x = mk(rnd() & 1, (uint64_t)(e + 16383), (mpfr_get_uj(t, MPFR_RNDN) + rnd() % 5 - 2) | (uint64_t)1 << 63);
			mpfr_clear(t);
		} else if (k == 4) {
			/* just inside an odd multiple of Pi/4: the reduced operand near pi/4, where a series needs the
			   most terms */
			mpfr_t t;
			mpfr_init2(t, 64);
			mpfr_mul_ui(t, P, 2 * (rnd() % 1000) + 1, MPFR_RNDZ);
			mpfr_div_2ui(t, t, 2, MPFR_RNDZ);
			long e = mpfr_get_exp(t) - 1;
			mpfr_mul_2si(t, t, 63 - e, MPFR_RNDZ);
			uint64_t m = mpfr_get_uj(t, MPFR_RNDZ) - (rnd() >> (10 + rnd() % 40));
			*x = mk(rnd() & 1, (uint64_t)(e + 16383), m | (uint64_t)1 << 63);
			mpfr_clear(t);
		} else *x = any(0x3FFF - 8, 0x3FFF + 4);
		break;
	case PATAN:
		if (k >= 7) {
			/* |y/x| from 1/4 to 4: the reduction's halvings, where the series needs the most terms */
			uint64_t e = 0x3FFF - 8 + rnd() % 16;
			*y = any(e, e + 1), *x = any(e, e + 1);
			break;
		}
		*y = k == 0 ? denormal() : any(0x3FFF - (k < 3 ? 200 : 8), 0x3FFF + (k < 3 ? 200 : 8));
		*x = k == 1 ? denormal() : any(0x3FFF - (k < 3 ? 200 : 8), 0x3FFF + (k < 3 ? 200 : 8));
		break;
	case XM1:
		if (k == 0) *x = denormal();
		else if (k == 1) *x = mk(rnd() & 1, 0x3FFF, (uint64_t)1 << 63);
		else if (k == 2) *x = any(1, 0x3FFF - 64);
		else *x = any(0x3FFE - 20, 0x3FFE);
		break;
	case YL2X:
		if (k == 0) *x = mk(0, 0x3FFF + 1 + rnd() % 32 - (rnd() & 1) * 33, (uint64_t)1 << 63); /* 2^k, not 1 */
		else if (k == 1) *x = mk(0, 0x3FFF, (uint64_t)1 << 63 | rnd() >> (8 + rnd() % 56) | 1); /* near 1, not 1 */
		else if (k == 2) *x = denormal(), x->se &= 0x7FFF;
		else *x = any(1, 0x7FFE), x->se &= 0x7FFF;
		/* y: of any size, products past the range at times */
		*y = rnd() % 4 == 0 ? any(1, 0x7FFE) : any(0x3FFF - 8, 0x3FFF + 8);
		break;
	default:
		if (k == 0) *x = denormal();
		else if (k == 1) *x = any(1, 0x3FFF - 64);
		else if (k == 2) *x = mk(0, 0x3FFF + rnd() % 20, rnd() | (uint64_t)1 << 63);    /* past the range */
		else if (k == 3) *x = mk(1, 0x3FFE, rnd() | (uint64_t)1 << 63);                 /* -1 < x <= -0.5 */
		else *x = any(0x3FFD - 16, 0x3FFC), x->m &= ~((uint64_t)1 << 62);
		*y = rnd() % 4 == 0 ? any(1, 0x7FFE) : any(0x3FFF - 8, 0x3FFF + 8);
		break;
	}
}

int main(int argc, char **argv)
{
	int n = argc > 1 ? atoi(argv[1]) : 40;
	state = argc > 2 ? strtoull(argv[2], 0, 0) : 1;
	if (state == 0) state = 1;
	int ncases = NOPS * 4 * n;
	mpfr_inits2(400, P, PI, (mpfr_ptr)0);
	mpfr_set_str(P, "C90FDAA22168C234C", 16, MPFR_RNDN);
	mpfr_div_2ui(P, P, 66, MPFR_RNDN);
	mpfr_const_pi(PI, MPFR_RNDN);
	printf(";; generated by tests/isa/i386/x87trans.c (%d cases, seed %s) with MPFR %s: see there\n",
	       ncases, argc > 2 ? argv[2] : "1", mpfr_get_version());
	printf("(in-package :isa.i386)\n(defconstant +x87t-ncases+ %d)\n", ncases);
	printf("(defparameter *x87t-cases* (make-array %d :element-type '(unsigned-byte 64) :initial-element 0))\n",
	       ncases * 9);
	printf("(declaim (type (simple-array (unsigned-byte 64) (%d)) *x87t-cases*))\n", ncases * 9);
	printf("(defun x87t-case (c words)\n  (let ((i (* c 9)))\n"
	       "    (dolist (w words) (setf (aref *x87t-cases* i) w) (setq i (+ i 1)))))\n");
	printf(";; the operations:");
	for (int op = 0; op < NOPS; op++) printf(" %s", names[op]);
	printf("\n");
	mpfr_t y, x, v;
	mpfr_inits2(400, y, x, v, (mpfr_ptr)0);
	int c = 0;
	for (int op = 0; op < NOPS; op++)
		for (int rc = 0; rc < 4; rc++)
			for (int i = 0; i < n; i++, c++) {
				struct x80 ya, xa;
				operands(op, &ya, &xa);
				int pc = (int)(rnd() % 3);
				int fcw = 0x7F | (pc == 0 ? 0 : pc == 1 ? 2 : 3) << 8 | rc << 10;
				get(y, ya);
				get(x, xa);
				exact(op, v, y, x);
				int flags;
				struct x80 r = put(v, rc_modes[rc], &flags);
				flags |= 32;
				if (((xa.se & 0x7FFF) == 0) || ((op == PATAN || op >= YL2X) && (ya.se & 0x7FFF) == 0))
					flags |= 2;
				printf("(x87t-case %d '(%d %d %llu %llu %llu %llu %llu %llu %d))\n", c, op, fcw,
				       (unsigned long long)ya.se, (unsigned long long)ya.m, (unsigned long long)xa.se,
				       (unsigned long long)xa.m, (unsigned long long)r.se, (unsigned long long)r.m, flags);
			}
	return 0;
}
