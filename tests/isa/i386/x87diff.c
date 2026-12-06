/* x87diff.c - the x87 forms of src/isa/i386 on this machine's own x87: the cases of i386_x87diff.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Writes, as Lisp (x87cases.lisp, loaded before x87diff.lisp), each x87
 * instruction of the table below run by the host CPU (an x86-64: its x87 is
 * the IA-32 x87, the instructions' bytes the same with no REX) on a random
 * state: a random FCW (masks, precision and rounding control; every mask
 * set in most cases), 0 to 8 random registers pushed (zeros, denormals,
 * pseudo-denormals, unnormals, infinities, NaNs, pseudo-NaNs, values near
 * overflow and underflow), random EFLAGS and a random memory operand at
 * [EAX]. The instruction is the table's bytes, run from a buffer this
 * program writes (so neither the C compiler nor an assembler come between),
 * between the setup and FNSAVE, which does not wait: an unmasked exception
 * stays pending. The x87 forms are checked against what the CPU did, not
 * against a golden file (src/isa/i386/x87.lisp's rules are the SDM's; the
 * CPU is the reference where the SDM leaves a choice).
 *
 * A case: (x87-case "NAME" (bytes...) fcw eflags n (eight values) (memory
 * words before) -> fcw fsw ftw (ST(0)..ST(7)) eflags (memory words after)
 * fsw-mask mem-mask): the eight values are loaded into R7..R0 and FNINIT
 * empties them, then the first N are pushed again (so every register's
 * contents are known): the memory is 128 bytes as 16 64-bit
 * words, little-endian; FSW-MASK the status bits the page defines (C0, C2,
 * C3 are undefined for most instructions); MEM-MASK one bit per memory byte
 * to compare (the instruction and data pointers of FNSTENV and FNSAVE
 * images are not kept).
 *
 * usage: x87diff CASES-PER-INSTRUCTION SEED
 */
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>

static uint64_t state;
static uint64_t rnd(void)
{
	state ^= state << 13;
	state ^= state >> 7;
	state ^= state << 17;
	return state;
}

/* memory operand kinds: what random value the operand gets */
enum { NONE, F32, F64, F80, I16, I32, I64, CW, ENV, SAVE, OUT };

struct insn {
	const char *name;
	unsigned char bytes[4];
	int len, mem, cc; /* cc: 1 if C0, C2, C3 are defined */
};

#define UNDEF_CC 0
#define ALL_CC 1
static const struct insn table[] = {
	/* the arithmetic, memory forms: ModRM 00 /n 000, [EAX] */
#define AR(N, D)                                                                            \
	{"f" N " m32fp", {0xD8, D << 3}, 2, F32, UNDEF_CC}, {"f" N " m64fp", {0xDC, D << 3}, 2, F64, UNDEF_CC}, \
	{"fi" N " m32int", {0xDA, D << 3}, 2, I32, UNDEF_CC}, {"fi" N " m16int", {0xDE, D << 3}, 2, I16, UNDEF_CC}, \
	{"f" N " st0, st1", {0xD8, 0xC1 | D << 3}, 2, NONE, UNDEF_CC},                       \
	{"f" N " st0, st0", {0xD8, 0xC0 | D << 3}, 2, NONE, UNDEF_CC}
	AR("add", 0), AR("mul", 1), AR("sub", 4), AR("subr", 5), AR("div", 6), AR("divr", 7),
	{"fadd st2, st0", {0xDC, 0xC2}, 2, NONE, UNDEF_CC}, {"fmul st2, st0", {0xDC, 0xCA}, 2, NONE, UNDEF_CC},
	{"fsubr st2, st0", {0xDC, 0xE2}, 2, NONE, UNDEF_CC}, {"fsub st2, st0", {0xDC, 0xEA}, 2, NONE, UNDEF_CC},
	{"fdivr st2, st0", {0xDC, 0xF2}, 2, NONE, UNDEF_CC}, {"fdiv st2, st0", {0xDC, 0xFA}, 2, NONE, UNDEF_CC},
	{"faddp st2, st0", {0xDE, 0xC2}, 2, NONE, UNDEF_CC}, {"fmulp st1, st0", {0xDE, 0xC9}, 2, NONE, UNDEF_CC},
	{"fsubrp st1, st0", {0xDE, 0xE1}, 2, NONE, UNDEF_CC}, {"fsubp st3, st0", {0xDE, 0xEB}, 2, NONE, UNDEF_CC},
	{"fdivrp st1, st0", {0xDE, 0xF1}, 2, NONE, UNDEF_CC}, {"fdivp st1, st0", {0xDE, 0xF9}, 2, NONE, UNDEF_CC},
	{"fsqrt", {0xD9, 0xFA}, 2, NONE, UNDEF_CC}, {"frndint", {0xD9, 0xFC}, 2, NONE, UNDEF_CC},
	{"fscale", {0xD9, 0xFD}, 2, NONE, UNDEF_CC}, {"fxtract", {0xD9, 0xF4}, 2, NONE, UNDEF_CC},
	{"fprem", {0xD9, 0xF8}, 2, NONE, ALL_CC}, {"fprem1", {0xD9, 0xF5}, 2, NONE, ALL_CC},
	{"fchs", {0xD9, 0xE0}, 2, NONE, UNDEF_CC}, {"fabs", {0xD9, 0xE1}, 2, NONE, UNDEF_CC},
	/* loads and stores */
	{"fld m32fp", {0xD9, 0x00}, 2, F32, UNDEF_CC}, {"fld m64fp", {0xDD, 0x00}, 2, F64, UNDEF_CC},
	{"fld m80fp", {0xDB, 0x28}, 2, F80, UNDEF_CC}, {"fld st2", {0xD9, 0xC2}, 2, NONE, UNDEF_CC},
	{"fild m16int", {0xDF, 0x00}, 2, I16, UNDEF_CC}, {"fild m32int", {0xDB, 0x00}, 2, I32, UNDEF_CC},
	{"fild m64int", {0xDF, 0x28}, 2, I64, UNDEF_CC},
	{"fst m32fp", {0xD9, 0x10}, 2, OUT, UNDEF_CC}, {"fst m64fp", {0xDD, 0x10}, 2, OUT, UNDEF_CC},
	{"fstp m32fp", {0xD9, 0x18}, 2, OUT, UNDEF_CC}, {"fstp m64fp", {0xDD, 0x18}, 2, OUT, UNDEF_CC},
	{"fstp m80fp", {0xDB, 0x38}, 2, OUT, UNDEF_CC}, {"fst st3", {0xDD, 0xD3}, 2, NONE, UNDEF_CC},
	{"fstp st1", {0xDD, 0xD9}, 2, NONE, UNDEF_CC},
	{"fist m16int", {0xDF, 0x10}, 2, OUT, UNDEF_CC}, {"fist m32int", {0xDB, 0x10}, 2, OUT, UNDEF_CC},
	{"fistp m16int", {0xDF, 0x18}, 2, OUT, UNDEF_CC}, {"fistp m32int", {0xDB, 0x18}, 2, OUT, UNDEF_CC},
	{"fistp m64int", {0xDF, 0x38}, 2, OUT, UNDEF_CC},
	{"fld1", {0xD9, 0xE8}, 2, NONE, UNDEF_CC}, {"fldl2t", {0xD9, 0xE9}, 2, NONE, UNDEF_CC},
	{"fldl2e", {0xD9, 0xEA}, 2, NONE, UNDEF_CC}, {"fldpi", {0xD9, 0xEB}, 2, NONE, UNDEF_CC},
	{"fldlg2", {0xD9, 0xEC}, 2, NONE, UNDEF_CC}, {"fldln2", {0xD9, 0xED}, 2, NONE, UNDEF_CC},
	{"fldz", {0xD9, 0xEE}, 2, NONE, UNDEF_CC},
	/* compares */
	{"fcom m32fp", {0xD8, 0x10}, 2, F32, ALL_CC}, {"fcom m64fp", {0xDC, 0x10}, 2, F64, ALL_CC},
	{"fcomp m32fp", {0xD8, 0x18}, 2, F32, ALL_CC}, {"fcomp m64fp", {0xDC, 0x18}, 2, F64, ALL_CC},
	{"ficom m16int", {0xDE, 0x10}, 2, I16, ALL_CC}, {"ficomp m32int", {0xDA, 0x18}, 2, I32, ALL_CC},
	{"fcom st2", {0xD8, 0xD2}, 2, NONE, ALL_CC}, {"fcomp st1", {0xD8, 0xD9}, 2, NONE, ALL_CC},
	{"fcompp", {0xDE, 0xD9}, 2, NONE, ALL_CC}, {"fucom st2", {0xDD, 0xE2}, 2, NONE, ALL_CC},
	{"fucomp st1", {0xDD, 0xE9}, 2, NONE, ALL_CC}, {"fucompp", {0xDA, 0xE9}, 2, NONE, ALL_CC},
	{"ftst", {0xD9, 0xE4}, 2, NONE, ALL_CC}, {"fxam", {0xD9, 0xE5}, 2, NONE, ALL_CC},
	{"fcomi st0, st1", {0xDB, 0xF1}, 2, NONE, UNDEF_CC}, {"fcomip st0, st2", {0xDF, 0xF2}, 2, NONE, UNDEF_CC},
	{"fucomi st0, st1", {0xDB, 0xE9}, 2, NONE, UNDEF_CC}, {"fucomip st0, st1", {0xDF, 0xE9}, 2, NONE, UNDEF_CC},
	/* the rest */
	{"fcmovb", {0xDA, 0xC1}, 2, NONE, UNDEF_CC}, {"fcmove", {0xDA, 0xCA}, 2, NONE, UNDEF_CC},
	{"fcmovbe", {0xDA, 0xD1}, 2, NONE, UNDEF_CC}, {"fcmovu", {0xDA, 0xD9}, 2, NONE, UNDEF_CC},
	{"fcmovnb", {0xDB, 0xC1}, 2, NONE, UNDEF_CC}, {"fcmovne", {0xDB, 0xCA}, 2, NONE, UNDEF_CC},
	{"fcmovnbe", {0xDB, 0xD1}, 2, NONE, UNDEF_CC}, {"fcmovnu", {0xDB, 0xD9}, 2, NONE, UNDEF_CC},
	{"fxch st1", {0xD9, 0xC9}, 2, NONE, UNDEF_CC}, {"fxch st3", {0xD9, 0xCB}, 2, NONE, UNDEF_CC},
	{"ffree st1", {0xDD, 0xC1}, 2, NONE, ALL_CC}, {"fincstp", {0xD9, 0xF7}, 2, NONE, UNDEF_CC},
	{"fdecstp", {0xD9, 0xF6}, 2, NONE, UNDEF_CC}, {"fnop", {0xD9, 0xD0}, 2, NONE, ALL_CC},
	{"fldcw", {0xD9, 0x28}, 2, CW, ALL_CC}, {"fnstcw", {0xD9, 0x38}, 2, OUT, ALL_CC},
	{"fnstsw m16", {0xDD, 0x38}, 2, OUT, ALL_CC}, {"fnclex", {0xDB, 0xE2}, 2, NONE, ALL_CC},
	{"fninit", {0xDB, 0xE3}, 2, NONE, ALL_CC},
	{"fnstenv", {0xD9, 0x30}, 2, OUT, ALL_CC}, {"fldenv", {0xD9, 0x20}, 2, ENV, ALL_CC},
	{"fnsave", {0xDD, 0x30}, 2, OUT, ALL_CC}, {"frstor", {0xDD, 0x20}, 2, SAVE, ALL_CC},
};
#define NINSN (sizeof table / sizeof table[0])

struct x80 { uint64_t lo; uint16_t hi; };

/* a random 80-bit register value: canonical ones mostly, and the encodings the x87 refuses */
static struct x80 gen80(void)
{
	uint64_t sign = rnd() & 1, m = rnd() | (uint64_t)1 << 63, e;
	switch (rnd() % 20) {
	case 0: e = 0, m = 0; break;
	case 1: e = 0x7FFF, m = (uint64_t)1 << 63; break;
	case 2: e = 0x7FFF, m |= (uint64_t)1 << 62; break;
	case 3: e = 0x7FFF, m &= ~((uint64_t)1 << 62); m |= 1; break;
	case 4: e = 0, m &= ~((uint64_t)1 << 63); m |= m == 0; break;     /* denormal */
	case 5: e = 0; break;                                             /* pseudo-denormal */
	case 6: e = 1 + rnd() % 0x7FFE, m >>= 1 + rnd() % 40; break;      /* unnormal */
	case 7: e = 0x7FFF, m &= ~((uint64_t)1 << 63); break;             /* pseudo-NaN or -infinity */
	case 8: e = 1 + rnd() % 70; break;
	case 9: e = 0x7FFE - rnd() % 3; break;
	case 10: e = 0x3FFF + rnd() % 64, m &= ~(uint64_t)0 << (rnd() % 64); m |= (uint64_t)1 << 63; break;
	case 11: e = 0x3FFF + rnd() % 64, m = (uint64_t)1 << 63; break;
	case 12: e = 0x3F80 + rnd() % 0x100; break;
	case 13: e = 0x3C00 + rnd() % 0x800; break;
	default: e = 0x3FFF - 8 + rnd() % 16; break;
	}
	return (struct x80){m, (uint16_t)(sign << 15 | e)};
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
	default: e = bias - 10 + rnd() % 20; break;
	}
	return sign << (we + wm) | e << wm | frac;
}

/* the block the code reads and writes, at RDI */
struct blk {
	uint16_t fcw; uint8_t pad0[14];
	uint8_t vals[80];       /* 16: the values pushed, 10 bytes each */
	uint8_t mem[128];       /* 96: [EAX] */
	uint8_t save[108];      /* 224: FNSAVE */
	uint8_t pad1[4];
	uint64_t flags_in;      /* 336 */
	uint64_t flags_out;     /* 344 */
};

_Static_assert(offsetof(struct blk, mem) == 96 && offsetof(struct blk, save) == 224
	&& offsetof(struct blk, flags_in) == 336, "the offsets the code uses");

typedef void (*fn)(struct blk *);

int main(int argc, char **argv)
{
	int n = argc > 1 ? atoi(argv[1]) : 40;
	state = 0x9E3779B97F4A7C15u * (uint64_t)(argc > 2 ? atoi(argv[2]) : 1);
	unsigned char *code = mmap(NULL, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (code == MAP_FAILED) return 1;
	printf(";;;; x87cases.lisp - generated by tests/isa/i386/x87diff.c: the host x87's results. GENERATED.\n");
	printf("(in-package :isa.i386)\n(defparameter *x87-cases* (quote (\n");
	for (unsigned k = 0; k < NINSN; k++) {
		const struct insn *in = &table[k];
		for (int c = 0; c < n; c++) {
			struct blk b;
			memset(&b, 0, sizeof b);
			int pc = (int)(rnd() % 4), rc = (int)(rnd() % 4);
			int masks = rnd() % 8 == 0 ? (int)(rnd() & 0x3F) : 0x3F;
			b.fcw = (uint16_t)(0x40 | masks | pc << 8 | rc << 10);
			int nv = (int)(rnd() % 10);
			if (nv > 8) nv = 2;
			for (int v = 0; v < 8; v++) {
				struct x80 x = gen80();
				memcpy(b.vals + 10 * v, &x.lo, 8);
				memcpy(b.vals + 10 * v + 8, &x.hi, 2);
			}
			for (int i = 0; i < 128; i++) b.mem[i] = (uint8_t)rnd();
			uint64_t w;
			struct x80 x;
			switch (in->mem) {
			case F32: w = gen_ieee(8, 23); memcpy(b.mem, &w, 4); break;
			case F64: w = gen_ieee(11, 52); memcpy(b.mem, &w, 8); break;
			case F80: x = gen80(); memcpy(b.mem, &x.lo, 8); memcpy(b.mem + 8, &x.hi, 2); break;
			case I16: case I32: case I64: w = rnd() >> (rnd() % 64); if (rnd() & 1) w = -w;
				memcpy(b.mem, &w, 8); break;
			case CW: w = (rnd() & 0xF3F) | 0x40; if (rnd() % 2) w |= 0x3F; memcpy(b.mem, &w, 2); break;
			case ENV: case SAVE:
				w = (rnd() & 0xF3F) | 0x3F | 0x40; memcpy(b.mem, &w, 2);           /* FCW */
				w = rnd() & 0x7F7F; memcpy(b.mem + 4, &w, 2);                      /* FSW, no B, no ES */
				w = rnd() & 0xFFFF; memcpy(b.mem + 8, &w, 2);                      /* FTW */
				for (int r = 0; r < 8 && in->mem == SAVE; r++) {
					x = gen80();
					memcpy(b.mem + 28 + 10 * r, &x.lo, 8);
					memcpy(b.mem + 28 + 10 * r + 8, &x.hi, 2);
				}
				break;
			}
			b.flags_in = 0x202 | (rnd() & 0x8D5);
			unsigned char *p = code;
			*p++ = 0xDB, *p++ = 0xE3;                                 /* fninit */
			/* the eight registers hold the eight values (R7 the first), then empty but NV pushed again */
			for (int v = 0; v < 8; v++) *p++ = 0xDB, *p++ = 0x6F, *p++ = (unsigned char)(16 + 10 * v);
			*p++ = 0xDB, *p++ = 0xE3;                                 /* fninit */
			*p++ = 0xD9, *p++ = 0x2F;                                 /* fldcw [rdi] */
			for (int v = 0; v < nv; v++) *p++ = 0xDB, *p++ = 0x6F, *p++ = (unsigned char)(16 + 10 * v);
			*p++ = 0xFF, *p++ = 0xB7, *p++ = 0x50, *p++ = 0x01, *p++ = 0, *p++ = 0;  /* push [rdi+336] */
			*p++ = 0x9D;                                              /* popfq */
			*p++ = 0x48, *p++ = 0x8D, *p++ = 0x47, *p++ = 0x60;       /* lea rax, [rdi+96] */
			*p++ = 0xDB, *p++ = 0xE2;                                 /* fnclex */
			memcpy(p, in->bytes, (size_t)in->len), p += in->len;
			*p++ = 0x9C;                                              /* pushfq */
			*p++ = 0x8F, *p++ = 0x87, *p++ = 0x58, *p++ = 0x01, *p++ = 0, *p++ = 0;  /* pop [rdi+344] */
			*p++ = 0xDD, *p++ = 0xB7, *p++ = 0xE0, *p++ = 0, *p++ = 0, *p++ = 0;     /* fnsave [rdi+224] */
			*p++ = 0xDB, *p++ = 0xE3;                                 /* fninit */
			*p++ = 0xC3;                                              /* ret */
			uint8_t mem_in[128];
			memcpy(mem_in, b.mem, 128);
			((fn)(void *)code)(&b);
			uint16_t fsw, ftw, fcw;
			memcpy(&fcw, b.save, 2);
			memcpy(&fsw, b.save + 4, 2);
			memcpy(&ftw, b.save + 8, 2);
			/* the memory bytes compared: all, but the pointers of an environment image */
			uint64_t mm[2] = {~(uint64_t)0, ~(uint64_t)0};
			if (!strcmp(in->name, "fnstenv") || !strcmp(in->name, "fnsave"))
				mm[0] &= ~((uint64_t)0xFFFF << 12) & ~((uint64_t)0xFFF << 16);
			printf(" (\"%s\" (", in->name);
			for (int i = 0; i < in->len; i++) printf(" #x%02X", in->bytes[i]);
			printf(") #x%X #x%llX %d (", b.fcw, (unsigned long long)b.flags_in, nv);
			for (int v = 0; v < 8; v++) {
				uint64_t lo; uint16_t hi;
				memcpy(&lo, b.vals + 10 * v, 8), memcpy(&hi, b.vals + 10 * v + 8, 2);
				printf(" #x%04X%016llX", hi, (unsigned long long)lo);
			}
			printf(")\n   (");
			for (int i = 0; i < 16; i++) { memcpy(&w, mem_in + 8 * i, 8); printf(" #x%llX", (unsigned long long)w); }
			printf(")\n   #x%X #x%X #x%X (", fcw, fsw, ftw);
			for (int r = 0; r < 8; r++) {
				uint64_t lo; uint16_t hi;
				memcpy(&lo, b.save + 28 + 10 * r, 8), memcpy(&hi, b.save + 28 + 10 * r + 8, 2);
				printf(" #x%04X%016llX", hi, (unsigned long long)lo);
			}
			printf(") #x%llX\n   (", (unsigned long long)b.flags_out);
			for (int i = 0; i < 16; i++) { memcpy(&w, b.mem + 8 * i, 8); printf(" #x%llX", (unsigned long long)w); }
			printf(") #x%X #x%llX%016llX)\n", in->cc ? 0xFFFF : 0xFFFF & ~0x4500,
			       (unsigned long long)mm[1], (unsigned long long)mm[0]);
		}
	}
	printf(")))\n");
	return 0;
}
