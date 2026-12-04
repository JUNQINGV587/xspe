/* SPDX-License-Identifier: GPL-3.0-or-later */
/* vaxgen: the VAX opcode table of GNU binutils (include/opcode/vax.h) as Lisp for src/isa/vax/gen.

   vaxgen -v VERSION -o FILE

   vaxgen includes VAX.H, the opcode table of the GNU assembler and
   disassembler (binutils, GPL-3.0-or-later), as it is, and reads the
   table votstrs[] itself. It writes FILE: one

     (defvaxenc addl2 "11000000 ........" :op #xC0 :args "rlml" :names ("addl2"))

   per opcode, in the order of the opcode bytes. The encoding is the first
   two bytes of the instruction stream, the first byte MSB first, in the
   notation of definsn (src/core/isa.lisp): a one-byte opcode's second
   byte is all '.' (it is the first operand specifier, which the
   semantics read); a two-byte opcode (first byte FD or FF) fixes both.
   :op is the opcode as the VAX Architecture Reference Manual writes it:
   the byte, or the 16-bit little-endian word of a two-byte opcode
   (FD 32 is #x32FD) [VAXARM].

   :args is binutils' operand string: one pair of letters per operand,
   the access type then the data type [VAXARM], "Operand Specifiers" *(unverified)*:
     access  r read, m modify, w write, a address, v bit field base,
             b branch displacement (in the stream, not a specifier)
     type    b byte, w word, l longword, q quadword, o octaword,
             f d g h the floating formats
   :names lists every mnemonic of the opcode, the first the name of the
   instruction (the one the semantics define): binutils gives several to
   some opcodes (bneq and bnequ; clrd, clrg and clrq; moval and movaf).
   Every name of an opcode must have the same access types and operand
   sizes; vaxgen stops otherwise.

   Errata. A line of binutils' table that the VAX Architecture Reference
   Manual contradicts is corrected in the header vaxgen is built with
   (errata.cmake writes a copy of vax.h with each line replaced, and
   stops when binutils' header no longer has the wrong line). ERRATA
   lists the same corrections, each with its reason, as a check: vaxgen
   stops when its input still has a wrong line (the copy was not used)
   or has neither (the table changed):
     cvtgf  "rgwh" -> "rgwf": CVTGF converts G_floating to F_floating
            [VAXARM], "CVT" *(unverified)*.

   The output depends only on the table, so a rerun gives identical bytes. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opcode/vax.h"

#define NVOT ((int)(sizeof votstrs / sizeof votstrs[0]))

static void die(const char *msg, const char *arg)
{
	fprintf(stderr, "vaxgen: %s%s%s\n", msg, arg ? " " : "", arg ? arg : "");
	exit(1);
}

static const struct {
	const char *name, *wrong, *right;
} errata[] = {
	{"cvtgf", "rgwh", "rgwf"},
};
#define NERRATA ((int)(sizeof errata / sizeof errata[0]))

/* the operand string of entry I, checked against ERRATA: the corrected
   header's */
static const char *args_of(int i)
{
	int e;
	for (e = 0; e < NERRATA; e++)
		if (strcmp(votstrs[i].name, errata[e].name) == 0) {
			if (strcmp(votstrs[i].detail.args, errata[e].wrong) == 0)
				die("built with binutils' uncorrected header (errata.cmake):", errata[e].name);
			if (strcmp(votstrs[i].detail.args, errata[e].right) != 0)
				die("an erratum's line is neither the wrong nor the right one:", errata[e].name);
		}
	return votstrs[i].detail.args;
}

static int size_of(char t)
{
	switch (t) {
	case 'b': return 1;
	case 'w': return 2;
	case 'l': case 'f': return 4;
	case 'q': case 'd': case 'g': return 8;
	case 'o': case 'h': return 16;
	}
	die("unknown data type in the table", NULL);
	return 0;
}

static int valid_args(const char *a)
{
	size_t n = strlen(a), k;
	if (n % 2)
		return 0;
	for (k = 0; k < n; k += 2)
		if (!strchr("rmwavb", a[k]) || !strchr("bwlqofdgh", a[k + 1]))
			return 0;
	return 1;
}

/* the same access types and sizes, operand by operand */
static int same_shape(const char *a, const char *b)
{
	size_t k;
	if (strlen(a) != strlen(b))
		return 0;
	for (k = 0; a[k]; k += 2)
		if (a[k] != b[k] || size_of(a[k + 1]) != size_of(b[k + 1]))
			return 0;
	return 1;
}

/* the opcode in stream order: the first byte in bits 15-8 */
static unsigned stream_key(unsigned code)
{
	return code > 0xFF ? ((code & 0xFF) << 8) | (code >> 8) : code << 8;
}

static int cmp_key(const void *x, const void *y)
{
	int i = *(const int *)x, j = *(const int *)y;
	unsigned a = stream_key((unsigned)votstrs[i].detail.code), b = stream_key((unsigned)votstrs[j].detail.code);
	if (a != b)
		return a < b ? -1 : 1;
	return i - j;                   /* table order among the names of one opcode */
}

static void bits8(FILE *out, unsigned v)
{
	int b;
	for (b = 7; b >= 0; b--)
		fputc((v >> b) & 1 ? '1' : '0', out);
}

int main(int argc, char **argv)
{
	const char *version = NULL, *outpath = NULL;
	int order[NVOT], n = 0, i, k, e;
	FILE *out;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc)
			version = argv[++i];
		else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
			outpath = argv[++i];
		else
			die("usage: vaxgen -v VERSION -o FILE", NULL);
	}
	if (!version || !outpath)
		die("usage: vaxgen -v VERSION -o FILE", NULL);
	for (e = 0; e < NERRATA; e++) {
		for (i = 0; i < NVOT; i++)
			if (votstrs[i].name[0] && strcmp(votstrs[i].name, errata[e].name) == 0)
				break;
		if (i == NVOT)
			die("erratum of an instruction the table lacks:", errata[e].name);
	}
	for (i = 0; i < NVOT; i++) {
		if (!votstrs[i].name[0])
			continue;               /* the end sentinel */
		if (!valid_args(args_of(i)))
			die("bad operand string of", votstrs[i].name);
		order[n++] = i;
	}
	qsort(order, (size_t)n, sizeof order[0], cmp_key);

	out = fopen(outpath, "w");
	if (!out)
		die("cannot write", outpath);
	fprintf(out, ";;;; opcodes.lisp - VAX instruction encodings (generated, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; GENERATED by tools/vaxgen (vaxgen) from GNU binutils %s, include/opcode/vax.h\n", version);
	fprintf(out, ";;;; (GPL-3.0-or-later) [BINUTILS], with vaxgen's errata [VAXARM].\n");
	fprintf(out, ";;;; Do not edit: build with -DXSPE_REGEN=ON and run the target vax-regen\n");
	fprintf(out, ";;;; (src/isa/vax/README.md). Each line: the first two bytes of the stream MSB\n");
	fprintf(out, ";;;; first, the opcode as the manual writes it, binutils' operand string (access\n");
	fprintf(out, ";;;; and data type of each operand) and every mnemonic of the opcode.\n\n");
	fprintf(out, "(in-package :isa.vax)\n\n");
	for (k = 0; k < n; ) {
		int first = order[k], j;
		unsigned code = (unsigned)votstrs[first].detail.code, key = stream_key(code);
		for (j = k + 1; j < n && stream_key((unsigned)votstrs[order[j]].detail.code) == key; j++)
			if (!same_shape(args_of(first), args_of(order[j])))
				die("names of one opcode with different operands:", votstrs[order[j]].name);
		fprintf(out, "(defvaxenc %s \"", votstrs[first].name);
		bits8(out, key >> 8);
		fputc(' ', out);
		if (code > 0xFF)
			bits8(out, key & 0xFF);
		else
			fputs("........", out);
		fprintf(out, "\" :op #x%02X :args \"%s\"\n  :names (", code, args_of(first));
		for (i = k; i < j; i++)
			fprintf(out, "%s\"%s\"", i > k ? " " : "", votstrs[order[i]].name);
		fprintf(out, "))\n");
		k = j;
	}
	if (fclose(out) != 0)
		die("cannot write", outpath);
	return 0;
}
