/* SPDX-License-Identifier: GPL-3.0-or-later */
/* alphagen: the Alpha AXP opcode table of GNU binutils (opcodes/alpha-opc.c) as Lisp for src/isa/alpha/gen.

   alphagen -v VERSION -o FILE -t NAME:EXT[,EXT...] [-t ...]

   alphagen is linked with ALPHA-OPC.C, the opcode table of the GNU
   assembler and disassembler (binutils, GPL-3.0-or-later), compiled as it
   is (config.h and bfd.h are ours: the two macros and two relocation
   numbers it needs), and reads the tables alpha_opcodes[] and
   alpha_operands[] itself. It writes FILE: one

     (defalphaenc addl.i "010000 ra:5 lit:8 1 0000000 rc:5" :in (:ev4 ...)
       :ext :base :syntax "addl Ra,#lit,Rc")

   per encoding of the targets. The encoding is the 32-bit instruction
   word MSB first, in the notation of definsn (src/core/isa.lisp): runs of
   0/1 for the bits of the entry's mask, name:width for an operand field,
   '.' for a bit that is neither (the operate format's bits 15-13 in its
   register form, which the handbook calls SBZ [AAH] 3.3.3).

   Fields, from alpha_operands[] (each operand's width and shift):
     ra rb rc    the integer registers at bits 25-21, 20-16, 4-0
     fa fb fc    the floating registers at the same places
     lit         the operate format's 8-bit literal, bits 20-13
     disp        the memory format's 16-bit displacement (bits 15-0) or the
                 branch format's 21-bit one (bits 20-0)
     hint        JMP/JSR/RET/JSR_COROUTINE's 14-bit hint, bits 13-0
     palfn       CALL_PAL's 26-bit function, bits 25-0
   A register operand that binutils writes as "must be R31/F31" (its fake
   operands ZA ZB ZC) is a field all the same, named by its place: the
   decoder does not test it, the semantics read or ignore it as the
   handbook says. Its class (r or f) is the class of the entry's other
   register operands: f when the entry has a floating register.

   Names. An instruction is named by binutils' mnemonic, with .i for the
   literal form of an operate instruction (addl, addl.i) and its
   qualifiers after '/' as binutils writes them (addt/sui, cvttq/svc).
   The name of a key (an encoding: match and mask) is the mnemonic that
   binutils' disassembler prints for a general word of it: the first
   entry in table order with no fake operand (or, when every entry has
   one, the first entry). An entry whose words all belong to another key's
   general entry (sextl in addl, mov in or, halt in call_pal, unop in
   ldq_u) is another spelling of that key: :also lists its syntax.

   Extensions. Each target names the extensions its model has: base, bwx,
   fix, cix, mvi. binutils tags its entries BASE, BWX, CIX and MAX (the
   handbook's MVI). Its CIX tag holds two extensions of the handbook
   [AAH] 4.? *(unverified)*, AMASK bit 1 FIX (the floating-point
   extension: the square roots and ITOFx of opcode 14, FTOIx of opcode 1C)
   and bit 2 CIX (the count extension: CTPOP CTLZ CTTZ of opcode 1C); the
   generator splits it by the opcode and the function: an entry of opcode
   14, or of opcode 1C in the floating-point format, is fix, else cix. The
   EV4-, EV5- and EV6-specific entries (binutils' EV4, EV5, EV6 tags: the
   PALcode instructions HW_MFPR, HW_LD, HW_REI ... of each chip) are left
   out: those opcodes (19 1B 1D 1E 1F) are reserved for PALcode, and an
   instruction of them outside PAL mode is an OPCDEC [AAH] 6.? *(unverified)*.
   The PALcode is the machine's (src/isa/alpha/README.md), so the generic
   entries pal19 ... pal1f (binutils BASE) name them.

   An overlap of two encodings in one target is an error, as is an operand
   the generator does not read. The output depends only on the table, so
   a rerun gives identical bytes. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opcode/alpha.h"

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "alphagen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

/* ---- extensions and targets -------------------------------------------- */

enum { X_BASE = 1, X_BWX = 2, X_FIX = 4, X_CIX = 8, X_MVI = 16 };

static const struct {
	const char *name;
	unsigned bit;
} ext_names[] = {
	{"base", X_BASE}, {"bwx", X_BWX}, {"fix", X_FIX}, {"cix", X_CIX}, {"mvi", X_MVI},
};

struct target {
	char name[32];
	unsigned exts;
};

static struct target targets[16];
static int ntargets;

static void parse_target(const char *s)
{
	struct target *t;
	const char *c = strchr(s, ':'), *p;
	if (!c || c == s || ntargets == 16)
		die("bad target %s (NAME:EXT,...)", s);
	t = &targets[ntargets++];
	memset(t, 0, sizeof *t);
	if ((size_t)(c - s) >= sizeof t->name)
		die("target name too long: %s", s);
	memcpy(t->name, s, (size_t)(c - s));
	p = c + 1;
	while (*p) {
		size_t n = strcspn(p, ","), i;
		for (i = 0; i < sizeof ext_names / sizeof ext_names[0]; i++)
			if (strlen(ext_names[i].name) == n && strncmp(ext_names[i].name, p, n) == 0)
				break;
		if (i == sizeof ext_names / sizeof ext_names[0])
			die("unknown extension %.*s", (int)n, p);
		t->exts |= ext_names[i].bit;
		p += n;
		if (*p == ',')
			p++;
	}
}

/* the extension of a table entry (header), or 0 for one left out */
static unsigned entry_ext(const struct alpha_opcode *op)
{
	unsigned f = op->flags;
	unsigned major = AXP_OP(op->opcode);
	if ((f & AXP_OPCODE_BASE) == 0 && (f & (AXP_OPCODE_BWX | AXP_OPCODE_CIX | AXP_OPCODE_MAX)) == 0)
		return 0; /* an EV4/EV5/EV6 PALcode instruction */
	if (f & AXP_OPCODE_BWX)
		return X_BWX;
	if (f & AXP_OPCODE_MAX)
		return X_MVI;
	if (f & AXP_OPCODE_CIX) {
		/* opcode 14; opcode 1C's floating-point format (FTOIT FTOIS):
		   its mask holds the 11-bit function */
		if (major == 0x14 || (major == 0x1C && op->mask == (0xFC000000u | 0xFFE0u)))
			return X_FIX;
		return X_CIX;
	}
	return X_BASE;
}

static const char *ext_keyword(unsigned x)
{
	switch (x) {
	case X_BASE: return ":base";
	case X_BWX: return ":bwx";
	case X_FIX: return ":fix";
	case X_CIX: return ":cix";
	case X_MVI: return ":mvi";
	default: return ":?";
	}
}

/* ---- operands --------------------------------------------------------- */

/* the operand indexes of alpha-opc.c, in its order (UNUSED is 0) */
enum {
	O_UNUSED, O_RA, O_RB, O_RC, O_FA, O_FB, O_FC, O_ZA, O_ZB, O_ZC, O_PRB, O_CPRB,
	O_RBA, O_RCA, O_DRC1, O_DRC2, O_DFC1, O_DFC2, O_LIT, O_MDISP, O_BDISP, O_PALFN,
	O_JMPHINT, O_RETHINT, O_NOPERANDS
};

static int has_fpr(const struct alpha_opcode *op)
{
	int k;
	for (k = 0; k < 4 && op->operands[k]; k++)
		if (alpha_operands[op->operands[k]].flags & AXP_OPERAND_FPR)
			return 1;
	return 0;
}

static int is_fake(int o)
{
	return (alpha_operands[o].flags & AXP_OPERAND_FAKE) != 0;
}

static int has_fake(const struct alpha_opcode *op)
{
	int k;
	for (k = 0; k < 4 && op->operands[k]; k++)
		if (is_fake(op->operands[k]))
			return 1;
	return 0;
}

/* the field name of operand O of entry OP; NULL when not read */
static const char *field_name(const struct alpha_opcode *op, int o)
{
	int f = has_fpr(op);
	switch (o) {
	case O_RA: return "ra";
	case O_RB: case O_PRB: case O_CPRB: return "rb";
	case O_RC: case O_DRC1: case O_DRC2: return "rc";
	case O_FA: return "fa";
	case O_FB: return "fb";
	case O_FC: case O_DFC1: case O_DFC2: return "fc";
	case O_ZA: return f ? "fa" : "ra";
	case O_ZB: return f ? "fb" : "rb";
	case O_ZC: return f ? "fc" : "rc";
	case O_LIT: return "lit";
	case O_MDISP: case O_BDISP: return "disp";
	case O_PALFN: return "palfn";
	case O_JMPHINT: case O_RETHINT: return "hint";
	default: return NULL;
	}
}

/* the assembler's text of operand O; NULL for a fake one */
static const char *operand_syntax(int o)
{
	switch (o) {
	case O_RA: return "Ra";
	case O_RB: return "Rb";
	case O_RC: case O_DRC1: case O_DRC2: return "Rc";
	case O_FA: return "Fa";
	case O_FB: return "Fb";
	case O_FC: case O_DFC1: case O_DFC2: return "Fc";
	case O_PRB: return "(Rb)";
	case O_CPRB: return "(Rb)";
	case O_LIT: return "#lit";
	case O_MDISP: return "disp";
	case O_BDISP: return "label";
	case O_PALFN: return "palfn";
	case O_JMPHINT: case O_RETHINT: return "hint";
	default: return NULL;
	}
}

/* ---- entries ---------------------------------------------------------- */

struct entry {
	const struct alpha_opcode *op;
	unsigned match, mask, ext;
	char name[48];
	char enc[160];
	char syntax[96];
	int general; /* no fake operand */
};

static struct entry *entries;
static int nentries;

static void cat(char *buf, size_t size, const char *fmt, ...)
{
	size_t n = strlen(buf);
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(buf + n, size - n, fmt, ap);
	va_end(ap);
}

static void build(struct entry *e, const struct alpha_opcode *op)
{
	const char *owner[32];
	int width[32];
	int k, b, lit = 0;
	memset(owner, 0, sizeof owner);
	memset(width, 0, sizeof width);
	e->op = op;
	e->mask = op->mask;
	e->match = op->opcode & op->mask;
	e->ext = entry_ext(op);
	e->general = !has_fake(op);
	for (k = 0; k < 4 && op->operands[k]; k++) {
		int o = op->operands[k];
		const struct alpha_operand *d = &alpha_operands[o];
		const char *f;
		if (o >= O_NOPERANDS)
			die("%s: operand %d not read", op->name, o);
		if (o == O_RBA || o == O_RCA)
			continue; /* a copy of another field */
		f = field_name(op, o);
		if (!f)
			die("%s: operand %d not read", op->name, o);
		if (o == O_LIT)
			lit = 1;
		for (b = d->shift; b < (int)(d->shift + d->bits); b++) {
			if (e->mask & (1u << b))
				die("%s: operand %s over a fixed bit", op->name, f);
			if (owner[b] && strcmp(owner[b], f) != 0)
				die("%s: operands %s and %s overlap", op->name, owner[b], f);
			owner[b] = f;
		}
		width[d->shift] = (int)d->bits;
	}
	e->enc[0] = 0;
	for (b = 31; b >= 0;) {
		if (e->mask & (1u << b)) {
			while (b >= 0 && (e->mask & (1u << b))) {
				cat(e->enc, sizeof e->enc, "%c", (e->match >> b) & 1 ? '1' : '0');
				b--;
			}
			cat(e->enc, sizeof e->enc, " ");
		} else if (owner[b]) {
			const char *f = owner[b];
			int lo = b;
			while (lo > 0 && owner[lo - 1] == f)
				lo--;
			cat(e->enc, sizeof e->enc, "%s:%d ", f, b - lo + 1);
			b = lo - 1;
		} else {
			while (b >= 0 && !(e->mask & (1u << b)) && !owner[b]) {
				cat(e->enc, sizeof e->enc, ".");
				b--;
			}
			cat(e->enc, sizeof e->enc, " ");
		}
	}
	e->enc[strlen(e->enc) - 1] = 0;
	snprintf(e->name, sizeof e->name, "%s%s", op->name, lit ? ".i" : "");
	snprintf(e->syntax, sizeof e->syntax, "%s", op->name);
	{
		int first = 1;
		for (k = 0; k < 4 && op->operands[k]; k++) {
			int o = op->operands[k];
			const char *s = operand_syntax(o);
			if (!s || is_fake(o))
				continue;
			if (o == O_PRB)
				cat(e->syntax, sizeof e->syntax, "%s", s);
			else
				cat(e->syntax, sizeof e->syntax, "%s%s", first ? " " : ",", s);
			first = 0;
		}
	}
}

static int in_target(const struct entry *e, const struct target *t)
{
	return e->ext != 0 && (e->ext & t->exts) != 0;
}

static int same_key(const struct entry *a, const struct entry *b)
{
	return a->match == b->match && a->mask == b->mask;
}

/* every word of A is a word of B's key */
static int within(const struct entry *a, const struct entry *b)
{
	return (a->mask & b->mask) == b->mask && (a->match & b->mask) == b->match;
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

/* the entry naming E's key in target T (header), or -1 when E's words
   belong to another key's general entry */
static int key_owner(int i, const struct target *t)
{
	int j, first = -1, firstgen = -1;
	for (j = 0; j < nentries; j++) {
		if (!in_target(&entries[j], t))
			continue;
		if (!same_key(&entries[j], &entries[i])) {
			if (entries[j].general && within(&entries[i], &entries[j]))
				return -1;
			continue;
		}
		if (first < 0)
			first = j;
		if (firstgen < 0 && entries[j].general)
			firstgen = j;
	}
	return firstgen >= 0 ? firstgen : first;
}

/* the canonical entry whose key holds E's words in target T, or -1 */
static int owner_of(int i, const struct target *t)
{
	int j, o;
	for (j = 0; j < nentries; j++) {
		if (!in_target(&entries[j], t) || !within(&entries[i], &entries[j]))
			continue;
		o = key_owner(j, t);
		if (o == j)
			return j;
	}
	return -1;
}

int main(int argc, char **argv)
{
	const char *version = NULL, *outpath = NULL;
	FILE *out;
	int i, j, t, n;
	int *canon; /* canon[t * nentries + i]: 1 when i names its key in target t */
	int *done;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc)
			version = argv[++i];
		else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
			outpath = argv[++i];
		else if (strcmp(argv[i], "-t") == 0 && i + 1 < argc)
			parse_target(argv[++i]);
		else
			die("usage: alphagen -v VERSION -o FILE -t NAME:EXT,... ...");
	}
	if (!version || !outpath || ntargets == 0)
		die("usage: alphagen -v VERSION -o FILE -t NAME:EXT,... ...");

	n = (int)alpha_num_opcodes;
	entries = calloc((size_t)n, sizeof *entries);
	if (!entries)
		die("out of memory");
	for (i = 0; i < n; i++) {
		struct entry e;
		if (entry_ext(&alpha_opcodes[i]) == 0)
			continue;
		build(&e, &alpha_opcodes[i]);
		entries[nentries++] = e;
	}

	canon = calloc((size_t)ntargets * (size_t)nentries, sizeof *canon);
	done = calloc((size_t)nentries, sizeof *done);
	if (!canon || !done)
		die("out of memory");
	for (t = 0; t < ntargets; t++)
		for (i = 0; i < nentries; i++)
			if (in_target(&entries[i], &targets[t]) && key_owner(i, &targets[t]) == i)
				canon[t * nentries + i] = 1;
	/* no two canonical encodings of a target overlap */
	for (t = 0; t < ntargets; t++)
		for (i = 0; i < nentries; i++)
			for (j = i + 1; j < nentries; j++) {
				const struct entry *a = &entries[i], *b = &entries[j];
				if (!canon[t * nentries + i] || !canon[t * nentries + j])
					continue;
				if (((a->match ^ b->match) & a->mask & b->mask) == 0)
					die("%s and %s overlap in target %s", a->name, b->name, targets[t].name);
			}
	/* one name per key */
	for (i = 0; i < nentries; i++)
		for (j = i + 1; j < nentries; j++) {
			int ci = 0, cj = 0;
			for (t = 0; t < ntargets; t++) {
				ci |= canon[t * nentries + i];
				cj |= canon[t * nentries + j];
			}
			if (ci && cj && strcmp(entries[i].name, entries[j].name) == 0 && !same_key(&entries[i], &entries[j]))
				die("two keys named %s", entries[i].name);
		}

	out = fopen(outpath, "w");
	if (!out)
		die("cannot write %s", outpath);
	fprintf(out, ";;;; opcodes.lisp - Alpha AXP instruction encodings (generated, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; GENERATED by tools/alphagen (alphagen) from GNU binutils %s, opcodes/alpha-opc.c\n", version);
	fprintf(out, ";;;; (GPL-3.0-or-later) [BINUTILS], for the targets");
	for (t = 0; t < ntargets; t++)
		fprintf(out, " %s", targets[t].name);
	fprintf(out, ".\n;;;; Do not edit: build with -DXSPE_REGEN=ON and run the target alpha-regen\n");
	fprintf(out, ";;;; (src/isa/alpha/README.md). Each line: the instruction word MSB first\n");
	fprintf(out, ";;;; (tools/alphagen/alphagen.c gives the field names), the models that have\n");
	fprintf(out, ";;;; the encoding, its extension, binutils' syntax, and the other spellings of\n");
	fprintf(out, ";;;; the same words.\n\n");
	fprintf(out, "(in-package :isa.alpha)\n\n");

	for (i = 0; i < nentries; i++) {
		int any = 0, first = 1, also = 0;
		for (t = 0; t < ntargets; t++)
			any |= canon[t * nentries + i];
		if (!any || done[i])
			continue;
		done[i] = 1;
		fprintf(out, "(defalphaenc %s \"%s\" :in (", entries[i].name, entries[i].enc);
		for (t = 0; t < ntargets; t++)
			if (canon[t * nentries + i]) {
				fprintf(out, "%s:%s", first ? "" : " ", targets[t].name);
				first = 0;
			}
		fprintf(out, ") :ext %s\n  :syntax ", ext_keyword(entries[i].ext));
		lisp_string(out, entries[i].syntax);
		/* the other spellings of these words in these targets */
		for (j = 0; j < nentries; j++) {
			int hit = 0;
			if (j == i)
				continue;
			for (t = 0; t < ntargets; t++)
				if (canon[t * nentries + i] && in_target(&entries[j], &targets[t])
				    && !canon[t * nentries + j] && owner_of(j, &targets[t]) == i)
					hit = 1;
			if (!hit)
				continue;
			fprintf(out, also ? " " : "\n  :also (");
			lisp_string(out, entries[j].syntax);
			also = 1;
		}
		fprintf(out, "%s)\n", also ? ")" : "");
	}
	if (fclose(out) != 0)
		die("cannot write %s", outpath);
	return 0;
}
