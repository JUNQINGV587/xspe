/* SPDX-License-Identifier: GPL-3.0-or-later */
/* pdp11gen: the PDP-11 opcode table of GNU binutils (opcodes/pdp11-opc.c) as Lisp for src/isa/pdp11/gen.

   pdp11gen -v VERSION -o FILE -t NAME:EXT[,EXT...] [-t ...]

   pdp11gen is linked with PDP11-OPC.C, the opcode table of the GNU
   assembler and disassembler (binutils, GPL-3.0-or-later), compiled as it
   is, and reads the tables pdp11_opcodes[] and pdp11_aliases[] itself
   (include/opcode/pdp11.h gives their types). It writes FILE: one

     (defpdp11enc mov "0001 ss:6 dd:6" :in (:lsi11 ...) :ext :basic
       :syntax "mov src,dst")

   per instruction of the targets. The encoding is the 16-bit instruction
   word MSB first, in the notation of definsn (src/core/isa.lisp): runs of
   0/1 for the bits of the entry's mask, name:width for an operand field.
   The fields, from binutils' operand types (PDP11_OPCODE_*), each at the
   bits the type leaves free in the mask, low to high as the disassembler
   opcodes/pdp11-dis.c reads them:

     dd:6         OP, and the destination of OP_OP, REG_OP, AC_OP: a general
                  operand, the mode in bits 5-3 and the register in 2-0
     ss:6         the source of OP_OP (bits 11-6), REG_OP_REV and OP_AC
                  (bits 5-0)
     fdd:6 fss:6  a floating-point operand: FOP, AC_FOP; FOP_AC (mode 0 is
                  an accumulator, not a general register)
     r:3          REG (bits 2-0); the register of REG_OP, REG_OP_REV and
                  REG_DISPL (bits 8-6)
     ac:2         an FPP accumulator AC0-AC3 (bits 7-6)
     off:8 off:6  DISPL's signed word offset, REG_DISPL's (SOB) unsigned one
     n:8 n:6 n:3  IMM8 (EMT, TRAP), IMM6 (MARK, XFC), IMM3 (SPL)

   The name of an instruction is binutils' mnemonic ('_' written '-':
   binutils' cl_3 is cl-3, a CLx of several flags). An alias of
   pdp11_aliases[] with the same word (bhis for bcc, trap for sys, the
   double-precision spellings of the FPP) is listed in :also.

   Targets. NAME is a model (src/isa/pdp11/model), EXTs binutils' extension
   names (include/opcode/pdp11.h: basic csm cis eis fis fpp leis mfpt mproc
   mxps spl ucode). An entry is in a target when its extension is one of the
   target's. The table's PDP11_NONE entries (the reserved words 000210-
   000227 and the catch-all) are left out: a word outside every
   instruction is the semantics' reserved instruction.

   The output depends only on the table, so a rerun gives identical bytes. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opcode/pdp11.h"

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "pdp11gen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

/* ---- extensions and targets ------------------------------------------- */

static const char *const ext_names[PDP11_EXT_NUM] = {
	[PDP11_NONE] = "none", [PDP11_BASIC] = "basic", [PDP11_CSM] = "csm", [PDP11_CIS] = "cis",
	[PDP11_EIS] = "eis", [PDP11_FIS] = "fis", [PDP11_FPP] = "fpp", [PDP11_LEIS] = "leis",
	[PDP11_MFPT] = "mfpt", [PDP11_MPROC] = "mproc", [PDP11_MXPS] = "mxps", [PDP11_SPL] = "spl",
	[PDP11_UCODE] = "ucode",
};

struct target {
	char name[32];
	int ext[PDP11_EXT_NUM];
};

static struct target targets[16];
static int ntargets;

static void parse_target(const char *s)
{
	const char *colon = strchr(s, ':'), *p;
	struct target *t;
	if (!colon || colon == s || (size_t)(colon - s) >= sizeof targets[0].name || ntargets == 16)
		die("bad target %s (NAME:EXT,...)", s);
	t = &targets[ntargets++];
	memset(t, 0, sizeof *t);
	memcpy(t->name, s, (size_t)(colon - s));
	for (p = colon + 1; *p;) {
		size_t n = strcspn(p, ",");
		int e, found = 0;
		for (e = 1; e < PDP11_EXT_NUM; e++)
			if (strlen(ext_names[e]) == n && strncmp(ext_names[e], p, n) == 0) {
				t->ext[e] = 1;
				found = 1;
			}
		if (!found)
			die("unknown extension %.*s in %s", (int)n, p, s);
		p += n;
		if (*p == ',')
			p++;
	}
}

/* append to a fixed buffer */
static void cat(char *buf, size_t size, const char *fmt, ...)
{
	size_t n = strlen(buf);
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(buf + n, size - n, fmt, ap);
	va_end(ap);
}

/* the fields of an operand type, MSB first, and the assembler's operand
   text; NULL for a type this generator does not read */
static const char *type_fields(int type, const char **syntax)
{
	switch (type) {
	case PDP11_OPCODE_NO_OPS: *syntax = ""; return "";
	case PDP11_OPCODE_REG: *syntax = "r"; return "r:3";
	case PDP11_OPCODE_OP: *syntax = "dst"; return "dd:6";
	case PDP11_OPCODE_REG_OP: *syntax = "r,dst"; return "r:3 dd:6";
	case PDP11_OPCODE_REG_OP_REV: *syntax = "src,r"; return "r:3 ss:6";
	case PDP11_OPCODE_AC_FOP: *syntax = "ac,fdst"; return "ac:2 fdd:6";
	case PDP11_OPCODE_OP_OP: *syntax = "src,dst"; return "ss:6 dd:6";
	case PDP11_OPCODE_DISPL: *syntax = "label"; return "off:8";
	case PDP11_OPCODE_REG_DISPL: *syntax = "r,label"; return "r:3 off:6";
	case PDP11_OPCODE_IMM8: *syntax = "#n"; return "n:8";
	case PDP11_OPCODE_IMM6: *syntax = "#n"; return "n:6";
	case PDP11_OPCODE_IMM3: *syntax = "#n"; return "n:3";
	case PDP11_OPCODE_FOP_AC: *syntax = "fsrc,ac"; return "ac:2 fss:6";
	case PDP11_OPCODE_FOP: *syntax = "fdst"; return "fdd:6";
	case PDP11_OPCODE_AC_OP: *syntax = "ac,dst"; return "ac:2 dd:6";
	case PDP11_OPCODE_OP_AC: *syntax = "src,ac"; return "ac:2 ss:6";
	default: return NULL;
	}
}

/* the bits the fields of FIELDS take (their widths summed) */
static int field_bits(const char *fields)
{
	int bits = 0;
	const char *p = fields;
	while ((p = strchr(p, ':')) != NULL)
		bits += atoi(++p);
	return bits;
}

/* the encoding of OP in ENC: the fixed bits of its mask MSB first, then
   its fields, which must take exactly the bits the mask leaves free, at
   the bottom of the word */
static void encoding(const struct pdp11_opcode *op, char *enc, size_t size, const char **syntax)
{
	const char *fields = type_fields(op->type, syntax);
	int b, free_bits, nf;
	if (!fields)
		die("%s: operand type %d", op->name, op->type);
	nf = field_bits(fields);
	for (free_bits = 0; free_bits < 16 && !((op->mask >> free_bits) & 1); free_bits++)
		;
	if (free_bits != nf || (unsigned int)op->mask != (0xFFFFu & ~((1u << free_bits) - 1u))
	    || (op->opcode & ~op->mask) != 0)
		die("%s: mask %04x does not leave its %d field bits free", op->name, op->mask, nf);
	enc[0] = 0;
	for (b = 15; b >= free_bits; b--) {
		cat(enc, size, "%c", ((op->opcode >> b) & 1) ? '1' : '0');
		if (b % 4 == 0 && b > free_bits)
			cat(enc, size, " ");
	}
	if (nf)
		cat(enc, size, " %s", fields);
}

static int in_target(const struct pdp11_opcode *op, const struct target *t)
{
	return op->extension > PDP11_NONE && op->extension < PDP11_EXT_NUM && t->ext[op->extension];
}

static void lisp_string(FILE *out, const char *s)
{
	fputc('"', out);
	for (; *s; s++) {
		if (*s == '"' || *s == '\\')
			fputc('\\', out);
		fputc(*s, out);
	}
	fputc('"', out);
}

/* ---- main ------------------------------------------------------------ */

int main(int argc, char **argv)
{
	const char *version = NULL, *outpath = NULL;
	FILE *out;
	int i, j, t;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc)
			version = argv[++i];
		else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
			outpath = argv[++i];
		else if (strcmp(argv[i], "-t") == 0 && i + 1 < argc)
			parse_target(argv[++i]);
		else
			die("usage: pdp11gen -v VERSION -o FILE -t NAME:EXT,... ...");
	}
	if (!version || !outpath || ntargets == 0)
		die("usage: pdp11gen -v VERSION -o FILE -t NAME:EXT,... ...");

	/* two entries with one word are an error: the table has one per key */
	for (i = 0; i < pdp11_num_opcodes; i++)
		for (j = 0; j < i; j++)
			if (pdp11_opcodes[i].extension != PDP11_NONE && pdp11_opcodes[j].extension != PDP11_NONE
			    && pdp11_opcodes[i].opcode == pdp11_opcodes[j].opcode
			    && pdp11_opcodes[i].mask == pdp11_opcodes[j].mask)
				die("%s and %s: one word", pdp11_opcodes[i].name, pdp11_opcodes[j].name);

	out = fopen(outpath, "w");
	if (!out)
		die("cannot write %s", outpath);
	fprintf(out, ";;;; opcodes.lisp - PDP-11 instruction encodings (generated, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; GENERATED by tools/pdp11gen (pdp11gen) from GNU binutils %s, opcodes/pdp11-opc.c\n",
		version);
	fprintf(out, ";;;; (GPL-3.0-or-later) [BINUTILS], for the targets");
	for (t = 0; t < ntargets; t++)
		fprintf(out, " %s", targets[t].name);
	fprintf(out, ".\n;;;; Do not edit: build with -DXSPE_REGEN=ON and run the target pdp11-regen\n");
	fprintf(out, ";;;; (src/isa/pdp11/README.md). Each line: the instruction word MSB first\n");
	fprintf(out, ";;;; (tools/pdp11gen/pdp11gen.c gives the field names), the models that have\n");
	fprintf(out, ";;;; the encoding, binutils' extension, its syntax and its aliases.\n\n");
	fprintf(out, "(in-package :isa.pdp11)\n\n");

	for (i = 0; i < pdp11_num_opcodes; i++) {
		const struct pdp11_opcode *op = &pdp11_opcodes[i];
		char enc[96], name[32];
		const char *syntax;
		int first = 1, also = 0, used = 0, k;
		if (op->extension == PDP11_NONE)
			continue;
		for (t = 0; t < ntargets; t++)
			if (in_target(op, &targets[t]))
				used = 1;
		if (!used)
			continue;
		encoding(op, enc, sizeof enc, &syntax);
		snprintf(name, sizeof name, "%s", op->name);
		for (k = 0; name[k]; k++)
			if (name[k] == '_')
				name[k] = '-';
		fprintf(out, "(defpdp11enc %s \"%s\" :in (", name, enc);
		for (t = 0; t < ntargets; t++)
			if (in_target(op, &targets[t])) {
				fprintf(out, "%s:%s", first ? "" : " ", targets[t].name);
				first = 0;
			}
		fprintf(out, ") :ext :%s\n  :syntax ", ext_names[op->extension]);
		{
			char s[64];
			snprintf(s, sizeof s, "%s%s%s", op->name, syntax[0] ? " " : "", syntax);
			lisp_string(out, s);
		}
		for (j = 0; j < pdp11_num_aliases; j++) {
			const struct pdp11_opcode *a = &pdp11_aliases[j];
			if (a->opcode != op->opcode || a->mask != op->mask)
				continue;
			fprintf(out, also ? " " : " :also (");
			lisp_string(out, a->name);
			also = 1;
		}
		fprintf(out, "%s)\n", also ? ")" : "");
	}
	if (fclose(out) != 0)
		die("cannot write %s", outpath);
	return 0;
}
