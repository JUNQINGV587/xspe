/* x80diff.c - the x87's double extended format's cases from this machine's x87.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Writes, as Lisp (x80cases.lisp, loaded before x80diff.lisp), random
 * operations on :ext80 bit patterns (src/core/float.lisp) run by the host
 * CPU's x87 FPU, with the result and the exception flags it gives: the
 * independent reference for the primitives on the x87's format and on its
 * precision control (:ext80/p24, :ext80/p53). Needs an x86 host (an x86-64
 * CPU has the x87). Every exception is masked; the instructions are given as
 * bytes, so the assembler's AT&T operand order does not come in.
 *
 * The operands are canonical encodings only (a zero, a denormal of exponent
 * 0, a normal of integer bit 1, an infinity, a NaN): the unnormals, pseudo-
 * denormals and pseudo-NaNs are the ISA's rule (src/isa/x86/x87.lisp), not
 * the format's.
 *
 * A case is 10 words: op, precision (0 64 bits, 1 24, 2 53: the FCW.PC
 * values 3, 0, 2), rounding mode (the kit's code), a (high 16 bits, low 64),
 * b (the same), the result (the same; a 32- or 64-bit result in the low
 * word) and the flags (the kit's mask: invalid 1, divide-by-zero 2, overflow
 * 4, underflow 8, inexact 16). A NaN result is written as the x87 gives it:
 * x80diff.lisp checks only that the kit's is a NaN too (the NaN rules are
 * the ISA's).
 *
 * usage: x80diff CASES-PER-OP-PRECISION-AND-MODE SEED
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { ADD, SUB, MUL, DIV, SQRT, RINT, TOD, TOS, FROMD, FROMS, I2F, NOPS };
static const char *const names[NOPS] = {"add", "sub", "mul", "div", "sqrt", "rint", "to-f64", "to-f32",
					"from-f64", "from-f32", "i2f"};
/* the x87's RC (0 nearest, 1 down, 2 up, 3 toward zero) for the kit's codes 0, 2, 3, 4 */
static const int kit_modes[4] = {0, 2, 3, 4};
static const int rc_of_kit[5] = {0, 0, 3, 2, 1};
/* FCW.PC of the kit's precision 0, 1, 2 */
static const int pc_of[3] = {3, 0, 2};

static uint64_t state;
static uint64_t rnd(void)
{
	state ^= state << 13;
	state ^= state >> 7;
	state ^= state << 17;
	return state;
}

struct x80 { uint64_t lo; uint16_t hi; } __attribute__((packed));

static struct x80 gen(void)
{
	uint64_t sign = rnd() & 1, m = rnd() | (uint64_t)1 << 63, e;
	switch (rnd() % 14) {
	case 0: e = 0, m = 0; break;                                      /* zero */
	case 1: e = 0x7FFF, m = (uint64_t)1 << 63; break;                 /* infinity */
	case 2: e = 0x7FFF, m |= (uint64_t)1 << 62; break;                /* quiet NaN */
	case 3: e = 0x7FFF, m &= ~((uint64_t)1 << 62); m |= 1; break;      /* signaling NaN */
	case 4: e = 0, m &= ~((uint64_t)1 << 63); m |= m == 0; break;     /* denormal */
	case 5: e = 1 + rnd() % 70; break;                                /* near underflow */
	case 6: e = 0x7FFE - rnd() % 3; break;                            /* near overflow */
	case 7: e = 0x3FFF - 2 + rnd() % 5; break;                        /* near 1 */
	case 8: e = 0x3FFF + rnd() % 64, m &= ~(uint64_t)0 << (rnd() % 64); m |= (uint64_t)1 << 63; break;
	case 9: e = 0x3FFF - 30 + rnd() % 60, m = (uint64_t)1 << 63 | (rnd() & 0xFFFF) << 20; break;  /* short */
	case 10: e = 0x3F80 + rnd() % 0x100; break;                       /* single's range */
	case 11: e = 0x3C00 + rnd() % 0x800; break;                       /* double's range */
	default: e = 0x3FFF - 200 + rnd() % 400; break;
	}
	return (struct x80){m, (uint16_t)(sign << 15 | e)};
}

/* B near A: the same exponent or one apart (cancellation, ties) */
static struct x80 near(struct x80 a)
{
	uint64_t e = a.hi & 0x7FFF;
	if (e == 0 || e >= 0x7FFE) return gen();
	e += (rnd() % 3) - 1;
	uint64_t m = a.lo ^ (rnd() & ((1u << (rnd() % 20)) - 1));
	return (struct x80){m | (uint64_t)1 << 63, (uint16_t)((rnd() & 1) << 15 | e)};
}

static uint64_t gen_ieee(int we, int wm)
{
	uint64_t emax = ((uint64_t)1 << we) - 1, bias = emax >> 1, sign = rnd() & 1;
	uint64_t frac = rnd() & (((uint64_t)1 << wm) - 1), e;
	switch (rnd() % 8) {
	case 0: e = 0, frac = 0; break;
	case 1: e = emax, frac = 0; break;
	case 2: e = emax, frac |= (uint64_t)1 << (wm - 1); break;
	case 3: e = emax, frac = (frac & (((uint64_t)1 << (wm - 1)) - 1)) | 1; break;
	case 4: e = 0, frac |= frac == 0; break;
	default: e = bias - 40 + rnd() % 80; break;
	}
	return sign << (we + wm) | e << wm | frac;
}

/* the instruction run on ST(1) = a and ST(0) = b (two operands) or ST(0) = a */
static uint16_t run(int op, int pc, int rc, struct x80 a, struct x80 b, struct x80 *r, uint64_t *w)
{
	uint16_t cw = (uint16_t)(0x7F | pc << 8 | rc << 10), sw;
	uint64_t mem = *w;
	__asm__ volatile("fninit; fldcw %0" : : "m"(cw));
	switch (op) {
	case ADD: case SUB: case MUL: case DIV:
		__asm__ volatile("fldt %0; fldt %1" : : "m"(a), "m"(b));
		break;
	case FROMD: case FROMS: case I2F: break;
	default: __asm__ volatile("fldt %0" : : "m"(a)); break;
	}
	__asm__ volatile("fnclex");
	switch (op) {
	case ADD: __asm__ volatile(".byte 0xDE, 0xC1" ::: "memory"); break;   /* FADDP: ST(1) + ST(0) */
	case SUB: __asm__ volatile(".byte 0xDE, 0xE9" ::: "memory"); break;   /* FSUBP: ST(1) - ST(0) */
	case MUL: __asm__ volatile(".byte 0xDE, 0xC9" ::: "memory"); break;   /* FMULP */
	case DIV: __asm__ volatile(".byte 0xDE, 0xF9" ::: "memory"); break;   /* FDIVP: ST(1) / ST(0) */
	case SQRT: __asm__ volatile(".byte 0xD9, 0xFA" ::: "memory"); break;  /* FSQRT */
	case RINT: __asm__ volatile(".byte 0xD9, 0xFC" ::: "memory"); break;  /* FRNDINT */
	case TOD: __asm__ volatile("fstpl %0" : "=m"(mem)); break;
	case TOS: __asm__ volatile("fstps %0" : "=m"(*(uint32_t *)&mem)); break;
	case FROMD: __asm__ volatile("fldl %0" : : "m"(mem)); break;
	case FROMS: __asm__ volatile("flds %0" : : "m"(*(uint32_t *)&mem)); break;
	case I2F: __asm__ volatile("fildll %0" : : "m"(mem)); break;
	}
	__asm__ volatile("fnstsw %0" : "=m"(sw));
	if (op == TOD || op == TOS)
		*w = op == TOS ? (uint32_t)mem : mem;
	else
		__asm__ volatile("fstpt %0" : "=m"(*r));
	__asm__ volatile("fninit");
	return sw;
}

int main(int argc, char **argv)
{
	int n = argc > 1 ? atoi(argv[1]) : 100;
	state = 0x9E3779B97F4A7C15u * (uint64_t)(argc > 2 ? atoi(argv[2]) : 1);
	int count = 0;
	printf(";;;; x80cases.lisp - generated by tests/core/x80diff.c: the host x87's results. GENERATED.\n");
	printf("(in-package :core)\n(defconstant +x80-ncases+ %d)\n", NOPS * 3 * 4 * n);
	printf("(declaim (type (simple-array (unsigned-byte 64) (%d)) *x80-cases*))\n", NOPS * 3 * 4 * n * 10);
	printf("(defparameter *x80-cases* (make-array %d :element-type '(unsigned-byte 64) :initial-contents '(\n",
	       NOPS * 3 * 4 * n * 10);
	for (int op = 0; op < NOPS; op++)
		for (int prec = 0; prec < 3; prec++)
			for (int mi = 0; mi < 4; mi++)
				for (int i = 0; i < n; i++) {
					int kit = kit_modes[mi];
					struct x80 a = gen(), b = rnd() % 3 == 0 ? near(a) : gen(), r = {0, 0};
					uint64_t w = 0;
					if (op == FROMD) w = gen_ieee(11, 52), a = (struct x80){w, 0};
					if (op == FROMS) w = gen_ieee(8, 23), a = (struct x80){w, 0};
					if (op == I2F) w = rnd() >> (rnd() % 64), w = rnd() & 1 ? -w : w, a = (struct x80){w, 0};
					if (op >= FROMD) b = (struct x80){0, 0};
					uint16_t sw = run(op, pc_of[prec], rc_of_kit[kit], a, b, &r, &w);
					if (op == TOD || op == TOS) r = (struct x80){w, 0};
					int fl = (sw & 1 ? 1 : 0) | (sw & 4 ? 2 : 0) | (sw & 8 ? 4 : 0) | (sw & 16 ? 8 : 0) |
						 (sw & 32 ? 16 : 0);
					printf(" %d %d %d #x%X #x%llX #x%X #x%llX #x%X #x%llX %d\n", op, prec, kit, a.hi,
					       (unsigned long long)a.lo, b.hi, (unsigned long long)b.lo, r.hi,
					       (unsigned long long)r.lo, fl);
					count++;
				}
	printf(")))\n;; %d cases: %s", count, names[0]);
	for (int op = 1; op < NOPS; op++) printf(" %s", names[op]);
	printf("\n");
	return 0;
}
