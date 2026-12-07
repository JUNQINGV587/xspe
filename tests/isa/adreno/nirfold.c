/* SPDX-License-Identifier: GPL-3.0-or-later */
/* nirfold: NIR's constant folding of the ALU operations Mesa's ir3 compiler maps to ir3 instructions, as Lisp
   forms for tests/isa/adreno/alu.lisp.

     nirfold OUT.lisp FP16-FLUSH

   Linked with Mesa's libnir.a (src/compiler/nir: nir_eval_const_opcode, nir_op_infos), built from the tarball
   cpmfile.json pins. For each operation of the table below and each width it is folded at, the inputs are a
   fixed set of edge values of each operand's kind and pseudo-random ones (xorshift32 from a fixed seed), and
   each is folded as turnip's shaders are: 32-bit denormals flushed (tu_device.cc: shaderDenormFlushToZeroFloat32),
   16-bit ones too when FP16-FLUSH is 1 (the a6xx and a7xx; the a8xx keeps them). Writes

     (nir-fold-mode FP16-FLUSH)                  first: the mode the folds were made in
     (nir-fold "op" WIDTH '(SRC ...) RESULT)     RESULT the folded bits (a boolean as 0 or 1)
     (nir-fold "op" WIDTH '(SRC ...) :poison)    NIR calls the result poison (no value)

   WIDTH is the width the operation's unsized operands have (nir_eval_const_opcode's bit_size). */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "nir.h"
#include "nir_constant_expressions.h"

enum kind { F, I, SH, B, F16, I16, I32, F32 }; /* F/I: the op's width; SH: a shift amount (32-bit); B: a bool;
						   F16, I16, F32, I32: a fixed width */

struct op {
	const char *name;
	int widths[2];
	enum kind src[3];
};

/* the NIR operations ir3_compiler_nir.c's emit_alu and create_cov map to ir3 instructions, and the widths
   they reach it at */
static const struct op ops[] = {
	{"fadd", {32, 16}, {F, F}}, {"fsub", {32, 16}, {F, F}}, {"fmul", {32, 16}, {F, F}},
	{"fmin", {32, 16}, {F, F}}, {"fmax", {32, 16}, {F, F}}, {"fmad", {32, 16}, {F, F, F}},
	{"flt", {32, 16}, {F, F}}, {"fge", {32, 16}, {F, F}}, {"feq", {32, 16}, {F, F}}, {"fneu", {32, 16}, {F, F}},
	{"fneg", {32, 16}, {F}}, {"fabs", {32, 16}, {F}}, {"fsat", {32, 16}, {F}}, {"fceil", {32, 16}, {F}},
	{"ffloor", {32, 16}, {F}}, {"ftrunc", {32, 16}, {F}}, {"fround_even", {32, 16}, {F}}, {"fsign", {32, 16}, {F}},
	{"fsin", {32, 16}, {F}}, {"fcos", {32, 16}, {F}}, {"frsq", {32, 16}, {F}}, {"frcp", {32, 16}, {F}},
	{"flog2", {32, 16}, {F}}, {"fexp2", {32, 16}, {F}}, {"fsqrt", {32, 16}, {F}},
	{"iabs", {32, 16}, {I}}, {"ineg", {32, 16}, {I}}, {"inot", {32, 16}, {I}},
	{"iadd", {32, 16}, {I, I}}, {"isub", {32, 16}, {I, I}}, {"iand", {32, 16}, {I, I}}, {"ior", {32, 16}, {I, I}},
	{"ixor", {32, 16}, {I, I}}, {"imax", {32, 16}, {I, I}}, {"umax", {32, 16}, {I, I}}, {"imin", {32, 16}, {I, I}},
	{"umin", {32, 16}, {I, I}}, {"ilt", {32, 16}, {I, I}}, {"ige", {32, 16}, {I, I}}, {"ieq", {32, 16}, {I, I}},
	{"ine", {32, 16}, {I, I}}, {"ult", {32, 16}, {I, I}}, {"uge", {32, 16}, {I, I}},
	{"uadd_sat", {32, 16}, {I, I}}, {"iadd_sat", {32, 16}, {I, I}}, {"usub_sat", {32, 16}, {I, I}},
	{"isub_sat", {32, 16}, {I, I}}, {"ishl", {32, 16}, {I, SH}}, {"ishr", {32, 16}, {I, SH}},
	{"ushr", {32, 16}, {I, SH}}, {"bitnz", {32, 16}, {I, SH}}, {"bitz", {32, 16}, {I, SH}},
	{"umul_16x16", {32, 0}, {I32, I32}}, {"imul24", {32, 0}, {I32, I32}}, {"umul24", {32, 0}, {I32, I32}},
	{"imul", {16, 0}, {I, I}}, {"bfm", {32, 0}, {I32, I32}},
	{"bit_count", {32, 16}, {I}}, {"ufind_msb_rev", {32, 0}, {I}}, {"ifind_msb_rev", {32, 0}, {I32}},
	{"find_lsb", {32, 0}, {I}}, {"bitfield_reverse", {32, 16}, {I}},
	{"iadd3", {32, 16}, {I, I, I}}, {"imad24_ir3", {32, 0}, {I32, I32, I32}},
	{"imadsh_mix16", {32, 0}, {I32, I32, I32}}, {"bcsel", {32, 16}, {B, I, I}}, {"icsel_eqz", {32, 16}, {I, I, I}},
	{"shrm_ir3", {32, 16}, {I, SH, I}}, {"shlm_ir3", {32, 16}, {I, SH, I}}, {"shrg_ir3", {32, 16}, {I, SH, I}},
	{"shlg_ir3", {32, 16}, {I, SH, I}}, {"andg_ir3", {32, 16}, {I, I, I}},
	/* the 8-bit dot products (emit_alu_dot_4x8_as_dp4acc, _as_dp2acc) */
	{"udot_4x8_uadd", {32, 0}, {I32, I32, I32}}, {"udot_4x8_uadd_sat", {32, 0}, {I32, I32, I32}},
	{"sudot_4x8_iadd", {32, 0}, {I32, I32, I32}}, {"sudot_4x8_iadd_sat", {32, 0}, {I32, I32, I32}},
	{"sdot_4x8_iadd", {32, 0}, {I32, I32, I32}}, {"sdot_4x8_iadd_sat", {32, 0}, {I32, I32, I32}},
	/* conversions (create_cov): WIDTH is the source's */
	{"f2f32", {16, 0}, {F}}, {"f2f16_rtne", {32, 0}, {F}}, {"f2f16_rtz", {32, 0}, {F}},
	{"f2i32", {32, 16}, {F}}, {"f2u32", {32, 16}, {F}}, {"f2i16", {32, 16}, {F}}, {"f2u16", {32, 16}, {F}},
	{"i2f32", {32, 16}, {I}}, {"u2f32", {32, 16}, {I}}, {"i2f16", {32, 16}, {I}}, {"u2f16", {32, 16}, {I}},
	{"i2i32", {16, 0}, {I}}, {"u2u32", {16, 0}, {I}}, {"i2i16", {32, 0}, {I}}, {"u2u16", {32, 0}, {I}},
	{"b2f32", {1, 0}, {B}}, {"b2f16", {1, 0}, {B}}, {"b2i32", {1, 0}, {B}}, {"b2i16", {1, 0}, {B}},
	{"fquantize2f16", {32, 0}, {F}},
};

static const uint32_t edge_f32[] = {
	0x00000000, 0x80000000, 0x3f800000, 0xbf800000, 0x3f000000, 0xbfc00000, 0x40000000, 0x40400000, 0xc0700000,
	0x00800000, 0x80800000, 0x7f7fffff, 0xff7fffff, 0x00000001, 0x80000001, 0x007fffff, 0x807fffff, 0x7f800000,
	0xff800000, 0x7fc00000, 0xffc00000, 0x7f800001, 0x3dcccccd, 0x40490fdb, 0xc0490fdb, 0x4b800001, 0x4f000000,
	0xcf000000, 0x4f800000, 0x3effffff, 0x3f7fffff, 0x447a0000, 0x477fe000, 0x38800000, 0x33800000, 0x3fc00000,
	0x40200000, 0xc0200000, 0x4b000001, 0x4effffff,
};
static const uint16_t edge_f16[] = {
	0x0000, 0x8000, 0x3c00, 0xbc00, 0x3800, 0xbe00, 0x4000, 0x4200, 0xc380, 0x0400, 0x8400, 0x7bff, 0xfbff,
	0x0001, 0x8001, 0x03ff, 0x83ff, 0x7c00, 0xfc00, 0x7e00, 0xfe00, 0x7c01, 0x2e66, 0x4248, 0xc248, 0x3bff,
	0x3e00, 0x4100, 0xc100, 0x6400, 0x7800, 0x1400,
};
static const uint32_t edge_i32[] = {
	0, 1, 2, 3, 0xffffffff, 0xfffffffe, 0x7fffffff, 0x80000000, 0x80000001, 0x7ffffffe, 0x55555555, 0xaaaaaaaa,
	0x0000ffff, 0xffff0000, 0x00008000, 0x00007fff, 0x00ffffff, 0x00800000, 0xff800000, 0x01000000, 0x12345678,
	0xfedcba98, 0x00010001, 0x0f0f0f0f, 31, 32, 0x10,
};
static const uint16_t edge_i16[] = {
	0, 1, 2, 3, 0xffff, 0xfffe, 0x7fff, 0x8000, 0x8001, 0x7ffe, 0x5555, 0xaaaa, 0x00ff, 0xff00, 0x0080, 0x007f,
	0x1234, 0xfedc, 0x0f0f, 15, 16, 0x10,
};
static const uint32_t edge_sh[] = {0, 1, 2, 7, 8, 15, 16, 17, 31, 32, 33, 47, 63, 64, 255, 0xffffffff};

#define NEDGE(a) (sizeof(a) / sizeof((a)[0]))

static uint32_t rng = 0x2545f491;
static uint32_t next(void)
{
	rng ^= rng << 13;
	rng ^= rng >> 17;
	rng ^= rng << 5;
	return rng;
}

/* the edge values of a kind at width W: count, and value K */
static unsigned edges(enum kind k, int w)
{
	switch (k) {
	case F: return w == 16 ? NEDGE(edge_f16) : NEDGE(edge_f32);
	case F16: return NEDGE(edge_f16);
	case F32: return NEDGE(edge_f32);
	case I: return w == 16 ? NEDGE(edge_i16) : NEDGE(edge_i32);
	case I16: return NEDGE(edge_i16);
	case I32: return NEDGE(edge_i32);
	case SH: return NEDGE(edge_sh);
	case B: return 2;
	}
	return 0;
}

static uint64_t edge(enum kind k, int w, unsigned i)
{
	switch (k) {
	case F: return w == 16 ? edge_f16[i] : edge_f32[i];
	case F16: return edge_f16[i];
	case F32: return edge_f32[i];
	case I: return w == 16 ? edge_i16[i] : edge_i32[i];
	case I16: return edge_i16[i];
	case I32: return edge_i32[i];
	case SH: return edge_sh[i];
	case B: return i;
	}
	return 0;
}

/* a pseudo-random value of a kind: a float's exponent kept near 1.0 half of the time, so sums and products
   stay finite and round */
static uint64_t random_value(enum kind k, int w)
{
	uint32_t r = next();
	switch (k) {
	case F:
	case F16:
	case F32:
		if ((k == F && w == 16) || k == F16)
			return (r & 1) ? (r >> 16) : (((r >> 16) & 0x83ff) | ((12 + (r >> 28) % 8) << 10));
		return (r & 1) ? next() : ((next() & 0x807fffff) | ((uint32_t)(120 + (r >> 27) % 16) << 23));
	case I:
		return w == 16 ? (r & 0xffff) : r;
	case I16: return r & 0xffff;
	case I32: return r;
	case SH: return (r & 1) ? (r >> 27) : (r >> 26);
	case B: return r & 1;
	}
	return 0;
}

static int width_of(enum kind k, int w)
{
	switch (k) {
	case F16:
	case I16: return 16;
	case F32:
	case I32:
	case SH: return 32;
	case B: return 1;
	default: return w;
	}
}

static void set(nir_const_value *v, int bits, uint64_t x)
{
	memset(v, 0, sizeof *v);
	switch (bits) {
	case 1: v->b = x & 1; break;
	case 8: v->u8 = x; break;
	case 16: v->u16 = x; break;
	case 32: v->u32 = x; break;
	default: v->u64 = x; break;
	}
}

static uint64_t get(const nir_const_value *v, int bits)
{
	switch (bits) {
	case 1: return v->b;
	case 8: return v->u8;
	case 16: return v->u16;
	case 32: return v->u32;
	default: return v->u64;
	}
}

static FILE *out;
static unsigned mode;
static long rows;

static void fold(const nir_op_info *info, nir_op o, const struct op *op, int w, const uint64_t *x)
{
	nir_const_value src[3], dst;
	nir_const_value *srcs[3] = {&src[0], &src[1], &src[2]};
	uint16_t poison = 0;
	for (unsigned i = 0; i < info->num_inputs; i++)
		set(&src[i], width_of(op->src[i], w), x[i]);
	memset(&dst, 0, sizeof dst);
	nir_eval_const_opcode(o, &dst, &poison, 1, w, srcs, mode);
	int ow = nir_alu_type_get_type_size(info->output_type);
	if (nir_alu_type_get_base_type(info->output_type) == nir_type_bool)
		ow = 1;
	else if (!ow)
		ow = w;
	fprintf(out, "(nir-fold \"%s\" %d '(", op->name, w);
	for (unsigned i = 0; i < info->num_inputs; i++)
		fprintf(out, "%s#x%llx", i ? " " : "", (unsigned long long)x[i]);
	if (poison & 1)
		fprintf(out, ") :poison)\n");
	else
		fprintf(out, ") #x%llx)\n", (unsigned long long)get(&dst, ow));
	rows++;
}

int main(int argc, char **argv)
{
	if (argc != 3 || (strcmp(argv[2], "0") && strcmp(argv[2], "1"))) {
		fprintf(stderr, "usage: nirfold OUT.lisp FP16-FLUSH (0 or 1)\n");
		return 1;
	}
	mode = FLOAT_CONTROLS_DENORM_FLUSH_TO_ZERO_FP32 | (argv[2][0] == '1' ? FLOAT_CONTROLS_DENORM_FLUSH_TO_ZERO_FP16 : 0);
	out = fopen(argv[1], "w");
	if (!out) {
		fprintf(stderr, "nirfold: %s: cannot open\n", argv[1]);
		return 1;
	}
	fprintf(out, "(in-package :isa.adreno)\n(nir-fold-mode %s)\n", argv[2]);
	for (size_t n = 0; n < sizeof ops / sizeof ops[0]; n++) {
		const struct op *op = &ops[n];
		int found = -1;
		for (unsigned o = 0; o < nir_num_opcodes; o++)
			if (nir_op_infos[o].name && !strcmp(nir_op_infos[o].name, op->name))
				found = o;
		if (found < 0) {
			fprintf(stderr, "nirfold: NIR has no operation %s\n", op->name);
			return 1;
		}
		const nir_op_info *info = &nir_op_infos[found];
		for (int k = 0; k < 2 && op->widths[k]; k++) {
			int w = op->widths[k];
			uint64_t x[3] = {0, 0, 0};
			unsigned na = info->num_inputs;
			/* every pair of edge values (every edge value alone for one operand, the first operand's edges
			   against the others' for three), then random ones */
			unsigned e0 = edges(op->src[0], w), e1 = na > 1 ? edges(op->src[1], w) : 1;
			for (unsigned i = 0; i < e0; i++)
				for (unsigned j = 0; j < e1; j++) {
					x[0] = edge(op->src[0], w, i);
					if (na > 1)
						x[1] = edge(op->src[1], w, j);
					if (na > 2)
						x[2] = edge(op->src[2], w, (i + j) % edges(op->src[2], w));
					fold(info, found, op, w, x);
				}
			for (unsigned r = 0; r < (na == 1 ? 200 : 400); r++) {
				for (unsigned i = 0; i < na; i++)
					x[i] = random_value(op->src[i], w);
				fold(info, found, op, w, x);
			}
		}
	}
	if (fclose(out)) {
		fprintf(stderr, "nirfold: %s: write failed\n", argv[1]);
		return 1;
	}
	fprintf(stderr, "nirfold: %ld folds\n", rows);
	return 0;
}
