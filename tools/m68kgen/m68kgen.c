/* SPDX-License-Identifier: GPL-3.0-or-later */
/* m68kgen: the 680x0 opcode table of GNU binutils (opcodes/m68k-opc.c) as Lisp for src/isa/m68k/gen.

   m68kgen -v VERSION -o FILE -t NAME:FLAG[,FLAG...][:-UNIT...] [-t ...]

   m68kgen is linked with M68K-OPC.C, the opcode table of the GNU assembler
   and disassembler (binutils, GPL-3.0-or-later), compiled as it is (only
   config.h is ours, an empty one, for its sysdep.h), and reads the table m68k_opcodes[]
   itself. It writes FILE: one

     (defm68kenc addb.ea.d "1101 dx:3 000 ea:6 | ................" :in (:m68000 ...)
                 :args ";bDd" :words 1)

   per encoding of the targets. The encoding is the instruction's first two
   words MSB first, in the notation of definsn (src/core/isa.lisp): runs of
   0/1 for the bits of the entry's mask, name:width for an operand field,
   '.' for the bits neither fixed nor an operand's (the immediate data and
   the extension words, which the semantics fetch). :words is the number
   of opcode words (1 or 2: the second is an extension of the operation,
   MULS.L's register word, a coprocessor's command word); a one-word
   instruction's second word is all '.'.

   Fields, from binutils' places (include/opcode/m68k.h and the
   disassembler's fetch_arg) and its kinds' widths:
     ea:6        a general effective address (mode bits 5-3, register 2-0)
     dr:3 dm:3   MOVE's destination (register bits 11-9, mode 8-6)
     dy dx       a data register at bits 2-0 (place s) / 11-9 (place d);
     ay ax       an address register likewise (also (An), (An)+, -(An), d16(An))
     q           an ADDQ/SUBQ/shift count, bits 11-9 (0 means 8)
     m           MOVEQ's 8-bit data; disp the 8-bit branch displacement
     t           TRAP's 4-bit vector / BKPT's 3-bit number
     d1 d2 d3, r1, a1, fp7 fp8 fp3, o2 o3, k, creg, list3, ctl8, n3,
     preg8, fc3 ...  a second-word field: the kind (d data, a address,
                 r either register, fp an FPU register, o a bit field's
                 offset or width, k a K-factor, creg MOVEC's register,
                 list an FMOVEM list, ctl FPU control registers, n data,
                 preg a PMMU register, fc a function code) and the place
                 (the bit position the field's low bit is at, as binutils
                 numbers its places: 1 bit 12, 2 bit 6, 3 bit 0, 7 bit 7,
                 8 bit 10, 9 bit 5)
     cache       CINV/CPUSH's cache field, bits 7-6
   The names of instructions are binutils' mnemonics (size letter
   included, addb) with a tag for each operand: ea, d, a, r (either kind),
   ri ((Rn) of CAS2), fp, pi ((An)+), pd (-(An)), ai ((An)), di (d16(An)),
   i (data), rel (a branch target), ccr sr usp, creg, list, fpcr, k, bf
   (a bit field), cache, abs, preg, fc: addb.ea.d, addb.d.ea. Two keys that
   would get one name get -2, -3 ... in table order.

   Targets. NAME is a model (src/isa/m68k/model), FLAGs binutils' arch
   flags (m68000 m68010 m68020 m68030 m68040 m68060 m68881 m68851 cpu32),
   -UNITs leave out a unit the model lacks: -fpu the floating-point
   coprocessor's (cpid 1), -mmu the PMMU's (68851/68030: cpid 0) and the
   68040/060 MMU's (F5xx), as the units sit in the F-line by their
   encoding. An entry is in a target if its arch has one of the target's
   flags and its unit is not left out.

   One encoding per key (match, mask) and target: the first entry of the
   table in the target (the assembler's preferred spelling: addqb before
   addb's quick form, dbf before dbra), whose operand string (:args) says
   which addressing modes each operand allows in that target (tstb ";b"
   on the 68020 and up, "$b" on the 68000). A key whose targets choose
   different operand strings is written once per string, each with its
   targets in :in.

   Left out: ColdFire's and Fido's own entries (their flags), the
   assembler's variable-size branches (place g: jbsr, jra, jhi, the
   aliases of the sized ones), and the debugger pseudo-instructions swbeg
   and swbegl (0x4AFC, ILLEGAL, with a table size after it). The
   coprocessor ID of an FPU entry, free in binutils' mask (the "I"
   operand; one fmovem entry's mask, 0xF2C0, leaves it half free), is
   fixed to 1: the 68040 and 68060 decode their FPU at ID 1
   only, and 68881/68882 systems put it there [M68000PM] 9.1 *(unverified)*.

   The output depends only on the table, so a rerun gives identical bytes. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opcode/m68k.h"

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "m68kgen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

/* ---- targets --------------------------------------------------------- */

enum { UNIT_INT, UNIT_FPU, UNIT_MMU, UNIT_CACHE };

struct target {
	char name[32];
	unsigned flags;
	int no_fpu, no_mmu;
};

static struct target targets[32];
static int ntargets;

static unsigned flag_of(const char *s, size_t n)
{
	static const struct { const char *name; unsigned flag; } t[] = {
		{"m68000", m68000}, {"m68010", m68010}, {"m68020", m68020},
		{"m68030", m68030}, {"m68040", m68040}, {"m68060", m68060},
		{"m68881", m68881}, {"m68851", m68851}, {"cpu32", cpu32},
	};
	size_t i;
	for (i = 0; i < sizeof t / sizeof t[0]; i++)
		if (strlen(t[i].name) == n && strncmp(t[i].name, s, n) == 0)
			return t[i].flag;
	die("unknown arch flag %.*s", (int)n, s);
	return 0;
}

static void parse_target(const char *s)
{
	struct target *t;
	const char *c = strchr(s, ':'), *p;
	if (!c || ntargets == 32)
		die("bad target %s (NAME:FLAG,...[:-UNIT...])", s);
	t = &targets[ntargets++];
	memset(t, 0, sizeof *t);
	if ((size_t)(c - s) >= sizeof t->name)
		die("target name too long: %s", s);
	memcpy(t->name, s, (size_t)(c - s));
	p = c + 1;
	for (;;) {
		size_t n = strcspn(p, ",:");
		if (n == 0)
			die("bad target %s", s);
		if (p[0] == '-') {
			if (n == 4 && strncmp(p, "-fpu", 4) == 0)
				t->no_fpu = 1;
			else if (n == 4 && strncmp(p, "-mmu", 4) == 0)
				t->no_mmu = 1;
			else
				die("unknown unit %.*s", (int)n, p);
		} else
			t->flags |= flag_of(p, n);
		p += n;
		if (*p == 0)
			break;
		p++;
	}
}

/* ---- entries --------------------------------------------------------- */

#define MAXF 12

struct field {
	char name[16];
	int lo, width;		/* in the 32-bit word of the first two opcode words */
};

struct entry {
	const struct m68k_opcode *op;
	int index;		/* in the table */
	unsigned match, mask;
	int words, unit;
	struct field f[MAXF];
	int nf;
	char tags[128];
};

static const char general_kinds[] = "*~%;@!&$?/<>|";

static int is_general(int k)
{
	return k != 0 && strchr(general_kinds, k) != NULL;
}

/* the width of an operand field of kind K at place P, 0 for none (data
   in the extension words, or nothing to store) */
static int kind_width(int k, int p)
{
	switch (k) {
	case 'D': case 'A': case 'F': case '+': case '-': case 'a': case 'd': case 'Q':
	case 't':
		return 3;
	case 'R': case 'r': case 'T':
		return 4;
	case 'O':
		return 6;
	case 'J':
		return 12;
	case 'k':
		return p == 'C' ? 7 : 3;
	case '#': case '^':
		return p == 's' ? 4 : p == 'C' ? 7 : p == '8' ? 3 : p == '3' ? 8 : 0;
	case 'M':
		return p == 's' ? 8 : 0;
	case 'B':
		return p == 'B' ? 8 : 0;
	case 'L': case 'l':
		return p == '3' ? 8 : p == '8' ? 3 : 0;
	case 's':
		return 3;
	case 'c':
		return 2;
	case '0': case '1': case '2': case '3': case 'W': case 'X': case 'Y': case 'Z':
	case 'f':
		return 5;
	default:
		return 0;
	}
}

/* the low bit of place P in the 32-bit word (the first word is bits 31-16),
   -1 for a place outside the first two words */
static int place_lo(int p)
{
	switch (p) {
	case 's': case 'b': case 'w': case 'l': case 'f': case 'F': case 'x': case 'p':
	case 'B':
		return 16;
	case 'd':
		return 16 + 9;
	case 'e':
		return 16 + 6;
	case '1':
		return 12;
	case '2':
		return 6;
	case '3': case 'j': case 'C':
		return 0;
	case '7':
		return 7;
	case '8':
		return 10;
	case '9':
		return 5;
	case 'E':
		return 9;
	case 'k':
		return 4;
	default:
		return -1;
	}
}

static const char *kind_base(int k)
{
	switch (k) {
	case 'D': return "d";
	case 'A': case '+': case '-': case 'a': case 'd': return "a";
	case 'F': return "fp";
	case 'Q': return "q";
	case 'R': case 'r': return "r";
	case 'T': case 't': return "t";
	case 'O': return "o";
	case 'J': return "creg";
	case 'k': return "k";
	case '#': case '^': return "n";
	case 'M': return "m";
	case 'B': return "disp";
	case 'L': case 'l': return "list";
	case 's': return "ctl";
	case 'c': return "cache";
	case '0': case '1': case '2': case '3': case 'W': case 'X': case 'Y': case 'Z': return "preg";
	case 'f': return "fc";
	default: return NULL;
	}
}

static const char *kind_tag(int k)
{
	if (is_general(k))
		return "ea";
	switch (k) {
	case 'D': return "d";
	case 'A': return "a";
	case 'R': return "r";
	case 'r': return "ri";
	case 'F': return "fp";
	case '+': return "pi";
	case '-': return "pd";
	case 'a': return "ai";
	case 'd': return "di";
	case 'Q': case 'M': case '#': case '^': case 'T': case 't': return "i";
	case 'B': return "rel";
	case 'C': return "ccr";
	case 'S': return "sr";
	case 'U': return "usp";
	case 'J': return "creg";
	case 'L': case 'l': return "list";
	case 's': return "fpcr";
	case 'k': return "k";
	case 'O': return "bf";
	case 'c': return "cache";
	case '_': return "abs";
	case '0': case '1': case '2': case '3': case 'W': case 'X': case 'Y': case 'Z':
	case 'V':
		return "preg";
	case 'f': return "fc";
	case 'I': return NULL;	/* the coprocessor ID: not an operand */
	default:
		return "";	/* unknown: the caller refuses it */
	}
}

static void add_field(struct entry *e, const char *base, int suffix, int lo, int width)
{
	struct field *f;
	char name[16];
	int i;
	if (suffix == 's')
		snprintf(name, sizeof name, "%sy", base);
	else if (suffix == 'd')
		snprintf(name, sizeof name, "%s%s", base, strcmp(base, "q") == 0 ? "" : "x");
	else if (suffix == '1' || suffix == '2' || suffix == '3' || suffix == '7' || suffix == '8'
		 || suffix == '9' || suffix == 'E')
		snprintf(name, sizeof name, "%s%c", base, suffix == 'E' ? 'e' : suffix);
	else
		snprintf(name, sizeof name, "%s", base);
	/* the bits the mask fixes are not the field's: keep the field only
	   when none is fixed (a field wholly fixed by the mask is dropped) */
	{
		unsigned bits = (width >= 32 ? 0xFFFFFFFFu : ((1u << width) - 1)) << lo;
		if ((e->mask & bits) == bits)
			return;
		if (e->mask & bits) {
			/* partly fixed (PFLUSH's fc: the mask fixes the
			   kind, one bit is SFC/DFC): the free bits, if one run */
			unsigned free = bits & ~e->mask;
			int l = 0, w = 0;
			while (!(free >> l & 1))
				l++;
			while (l + w < 32 && (free >> (l + w) & 1))
				w++;
			if ((free >> (l + w)) != 0)
				die("%s: field %s split by the mask %08x", e->op->name, name, e->mask);
			lo = l;
			width = w;
		}
	}
	for (i = 0; i < e->nf; i++) {
		f = &e->f[i];
		if (f->lo < lo + width && lo < f->lo + f->width) {
			if (f->lo == lo && f->width == width)
				return;	/* the same bits again (Ft: fp7 fp8 both; DD) */
			die("%s %s: fields %s and %s overlap", e->op->name, e->op->args, f->name, name);
		}
		if (strcmp(f->name, name) == 0)
			die("%s %s: two fields %s", e->op->name, e->op->args, name);
	}
	if (e->nf == MAXF)
		die("%s: too many fields", e->op->name);
	f = &e->f[e->nf++];
	snprintf(f->name, sizeof f->name, "%s", name);
	f->lo = lo;
	f->width = width;
}

static int classify(const struct entry *e)
{
	unsigned w1 = e->match >> 16;
	if ((w1 & 0xF000) != 0xF000)
		return UNIT_INT;
	switch ((w1 >> 9) & 7) {
	case 0: return UNIT_MMU;		/* 68851, the 68030's PMMU */
	case 1: return UNIT_FPU;
	case 2: return (w1 & 0x0100) ? UNIT_MMU : UNIT_CACHE;	/* F5xx: 68040/060 MMU; F4xx CINV/CPUSH */
	default: return UNIT_INT;		/* F6xx MOVE16, F8xx LPSTOP/TBL */
	}
}

static void build(struct entry *e, const struct m68k_opcode *op, int index)
{
	const char *a = op->args;
	int two = 0;
	memset(e, 0, sizeof *e);
	e->op = op;
	e->index = index;
	e->match = (unsigned)op->opcode;
	e->mask = (unsigned)op->match;
	if (*a == '.') {
		two = 1;
		a++;
	}
	/* the FPU's coprocessor ID, free in binutils' mask: 1 (header) */
	if (strchr(op->args, 'I')) {
		e->mask |= 0x0E000000;
		e->match = (e->match & ~0x0E000000u) | 0x02000000;
	}
	if (e->mask & 0xFFFF)
		two = 1;
	for (; a[0] && a[1]; a += 2) {
		int k = a[0], p = a[1], w, lo;
		const char *tag = kind_tag(k);
		if (tag && *tag == 0)
			die("%s %s: unknown operand kind %c", op->name, op->args, k);
		if (tag) {
			size_t n = strlen(e->tags);
			/* bit-field offset and width are one operand {o:w} */
			if (!(strcmp(tag, "bf") == 0 && n >= 2 && strcmp(e->tags + n - 2, "bf") == 0))
				snprintf(e->tags + n, sizeof e->tags - n, "%s%s", n ? "." : "", tag);
		}
		if (k == 'X')
			p = '8';
		if (is_general(k)) {
			if (p == 'd') {
				add_field(e, "dr", 0, 16 + 9, 3);
				add_field(e, "dm", 0, 16 + 6, 3);
			} else if (place_lo(p) == 16 || p == '/')
				add_field(e, "ea", 0, 16, 6);
			else
				die("%s %s: general operand at place %c", op->name, op->args, p);
			continue;
		}
		w = kind_width(k, p);
		if (w == 0)
			continue;
		if (p == 'D' || p == 't') {
			int p1 = p == 'D' ? '1' : '7', p2 = p == 'D' ? '3' : '8';
			add_field(e, kind_base(k), p1, place_lo(p1), w);
			add_field(e, kind_base(k), p2, place_lo(p2), w);
			two = 1;
			continue;
		}
		lo = place_lo(p);
		if (lo < 0)
			continue;	/* the third word (CAS2): the semantics read it */
		if (lo < 16)
			two = 1;
		add_field(e, kind_base(k), p, lo, w);
	}
	e->words = two ? 2 : 1;
	e->unit = classify(e);
}

static void encoding(const struct entry *e, char *out, size_t size)
{
	int bit = 31, n = 0, i;
	out[0] = 0;
	while (bit >= 0) {
		int f = -1;
		if (bit == 15) {
			n += snprintf(out + n, size - n, " |");
			if (e->words == 1) {
				n += snprintf(out + n, size - n, " ................");
				break;
			}
		}
		for (i = 0; i < e->nf; i++)
			if (e->f[i].lo + e->f[i].width - 1 == bit)
				f = i;
		if (f >= 0) {
			n += snprintf(out + n, size - n, " %s:%d", e->f[f].name, e->f[f].width);
			bit -= e->f[f].width;
			continue;
		}
		/* a run of fixed and free bits, up to a field or the word's end */
		n += snprintf(out + n, size - n, " ");
		do {
			out[n++] = (e->mask >> bit & 1) ? ((e->match >> bit & 1) ? '1' : '0') : '.';
			out[n] = 0;
			bit--;
			for (i = 0, f = -1; i < e->nf; i++)
				if (e->f[i].lo + e->f[i].width - 1 == bit)
					f = i;
		} while (bit >= 0 && bit != 15 && f < 0);
	}
	if (out[0] == ' ')
		memmove(out, out + 1, strlen(out));
}

/* ---- main ------------------------------------------------------------ */

static struct entry *entries;
static int nentries;

static int in_target(const struct entry *e, const struct target *t)
{
	if (!(e->op->arch & t->flags))
		return 0;
	if (e->unit == UNIT_FPU && t->no_fpu)
		return 0;
	if (e->unit == UNIT_MMU && t->no_mmu)
		return 0;
	return 1;
}

static int skipped(const struct m68k_opcode *op)
{
	const char *a;
	if (!(op->arch & (m68000 | m68010 | m68020 | m68030 | m68040 | m68060 | m68881 | m68851 | cpu32)))
		return 1;
	if (strcmp(op->name, "swbeg") == 0 || strcmp(op->name, "swbegl") == 0)
		return 1;
	for (a = op->args + (op->args[0] == '.'); a[0] && a[1]; a += 2)
		if (a[1] == 'g')
			return 1;
	return 0;
}

int main(int argc, char **argv)
{
	const char *version = NULL, *outpath = NULL;
	FILE *out;
	int i, j, t;
	/* chosen[t][i]: the entry target t takes for the key of entry i (-1) */
	int *chosen, *done;
	char (*names)[64];
	int *owner;
	int nnames = 0;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc)
			version = argv[++i];
		else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
			outpath = argv[++i];
		else if (strcmp(argv[i], "-t") == 0 && i + 1 < argc)
			parse_target(argv[++i]);
		else
			die("usage: m68kgen -v VERSION -o FILE -t NAME:FLAG,...[:-UNIT] ...");
	}
	if (!version || !outpath || ntargets == 0)
		die("usage: m68kgen -v VERSION -o FILE -t NAME:FLAG,...[:-UNIT] ...");

	entries = calloc((size_t)m68k_numopcodes, sizeof *entries);
	if (!entries)
		die("out of memory");
	for (i = 0; i < m68k_numopcodes; i++) {
		if (skipped(&m68k_opcodes[i]))
			continue;
		build(&entries[nentries++], &m68k_opcodes[i], i);
	}

	/* each target's entry for each key: the first in table order */
	chosen = malloc(sizeof *chosen * (size_t)ntargets * (size_t)nentries);
	done = calloc((size_t)nentries, sizeof *done);
	names = calloc((size_t)nentries, sizeof *names);
	owner = calloc((size_t)nentries, sizeof *owner);
	if (!chosen || !done || !names || !owner)
		die("out of memory");
	for (t = 0; t < ntargets; t++)
		for (i = 0; i < nentries; i++) {
			chosen[t * nentries + i] = -1;
			if (!in_target(&entries[i], &targets[t]))
				continue;
			for (j = 0; j < i; j++)
				if (entries[j].match == entries[i].match && entries[j].mask == entries[i].mask
				    && in_target(&entries[j], &targets[t]))
					break;
			if (j == i)
				chosen[t * nentries + i] = i;
		}

	out = fopen(outpath, "w");
	if (!out)
		die("cannot write %s", outpath);
	fprintf(out, ";;;; opcodes.lisp - 680x0 instruction encodings (generated, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; GENERATED by tools/m68kgen (m68kgen) from GNU binutils %s, opcodes/m68k-opc.c\n", version);
	fprintf(out, ";;;; (GPL-3.0-or-later) [BINUTILS], for the targets");
	for (t = 0; t < ntargets; t++)
		fprintf(out, " %s", targets[t].name);
	fprintf(out, ".\n;;;; Do not edit: build with -DXSPE_REGEN=ON and run the target m68k-regen\n");
	fprintf(out, ";;;; (src/isa/m68k/README.md). Each line: the first two opcode words MSB first\n");
	fprintf(out, ";;;; (tools/m68kgen/m68kgen.c gives the field names), the models that have\n");
	fprintf(out, ";;;; the encoding, binutils' operand string and the number of opcode words.\n\n");
	fprintf(out, "(in-package :isa.m68k)\n\n");

	/* keys in table order of their first entry; per key, one line per
	   distinct chosen entry's operand string */
	for (i = 0; i < nentries; i++) {
		int seen[32], nseen = 0, s;
		if (done[i])
			continue;
		for (j = i; j < nentries; j++)
			if (entries[j].match == entries[i].match && entries[j].mask == entries[i].mask)
				done[j] = 1;
		/* the distinct chosen entries of this key, in target order */
		for (t = 0; t < ntargets; t++) {
			int c = -1;
			for (j = i; j < nentries; j++)
				if (chosen[t * nentries + j] >= 0 && entries[j].match == entries[i].match
				    && entries[j].mask == entries[i].mask) {
					c = j;
					break;
				}
			if (c < 0)
				continue;
			for (s = 0; s < nseen; s++)
				if (strcmp(entries[seen[s]].op->args, entries[c].op->args) == 0)
					break;
			if (s == nseen)
				seen[nseen++] = c;
		}
		for (s = 0; s < nseen; s++) {
			const struct entry *e = &entries[seen[s]];
			char name[64], enc[256];
			int k, dup = 1, first = 1;
			snprintf(name, sizeof name, "%s%s%s", e->op->name, e->tags[0] ? "." : "", e->tags);
			/* a name another key took: -2, -3 ... (header) */
			for (;;) {
				char cand[64];
				int clash = 0;
				if (dup == 1)
					snprintf(cand, sizeof cand, "%s", name);
				else
					snprintf(cand, sizeof cand, "%s-%d", name, dup);
				for (k = 0; k < nnames; k++)
					if (strcmp(names[k], cand) == 0 && owner[k] != i)
						clash = 1;
				if (!clash) {
					snprintf(name, sizeof name, "%s", cand);
					break;
				}
				dup++;
			}
			for (k = 0; k < nnames; k++)
				if (strcmp(names[k], name) == 0)
					break;
			if (k == nnames) {
				owner[nnames] = i;
				snprintf(names[nnames++], sizeof names[0], "%s", name);
			}
			encoding(e, enc, sizeof enc);
			fprintf(out, "(defm68kenc %s \"%s\" :in (", name, enc);
			for (t = 0; t < ntargets; t++) {
				int c = -1;
				for (j = i; j < nentries; j++)
					if (chosen[t * nentries + j] >= 0 && entries[j].match == e->match
					    && entries[j].mask == e->mask) {
						c = j;
						break;
					}
				if (c >= 0 && strcmp(entries[c].op->args, e->op->args) == 0) {
					fprintf(out, "%s:%s", first ? "" : " ", targets[t].name);
					first = 0;
				}
			}
			fprintf(out, ")\n  :args \"");
			for (k = 0; e->op->args[k]; k++) {
				if (e->op->args[k] == '"' || e->op->args[k] == '\\')
					fputc('\\', out);
				fputc(e->op->args[k], out);
			}
			fprintf(out, "\" :words %d)\n", e->words);
		}
	}
	if (fclose(out) != 0)
		die("cannot write %s", outpath);
	return 0;
}
