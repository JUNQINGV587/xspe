/* SPDX-License-Identifier: GPL-3.0-or-later */
/* shgen: the SuperH opcode table of GNU binutils (opcodes/sh-opc.h) as Lisp for src/isa/sh/gen.

   shgen -v VERSION -o FILE -t NAME:ARCH [-t ...]

   shgen includes SH-OPC.H, the opcode table of the GNU assembler and
   disassembler (binutils, GPL-3.0-or-later), as it is (only bfd.h is
   ours, an empty one), and reads the table sh_table[] itself. It writes
   FILE: one

     (defshenc add.i.n "0111 n:4 i:8" :in (:sh1 :sh2 :sh3 :sh4)
       :syntax "add #imm,Rn")

   per encoding of the targets. The encoding is the 16-bit instruction
   word MSB first, in the notation of definsn (src/core/isa.lisp): runs of
   0/1 for the fixed nibbles, name:width for an operand field. The fields,
   from binutils' nibble kinds (sh_nibble_type, and the disassembler
   opcodes/sh-dis.c for where each kind sits):

     n:4 m:4   REG_N, REG_M: a general register (or an FPU register: the
               instruction says which); binutils names the first register
               nibble n, also where the manual calls it m (LDC Rm,SR)
     dn:3      REG_N_D, the nibble nnn0: a double register DR(2 dn)
     vn:2 vm:2 REG_NM, the nibble nnmm: the vectors FV(4 vn), FV(4 vm)
     vn:2      REG_N_B01, the nibble nn01 of FTRV: FV(4 vn)
     b:3       REG_B, the nibble 1bbb: the banked register Rb_BANK
     i:8       IMM0_8S, IMM0_8U, IMM1_8: an 8-bit immediate (the
               semantics say whether it is signed)
     d:4 d:8 d:12   a displacement: IMM0_4, IMM1_4 and their BY2 and BY4
               forms, IMM0_8BY2/BY4, PCRELIMM_8BY2/BY4, BRANCH_8, BRANCH_12
               (the semantics scale it and say whether it is signed)

   The name of an instruction is binutils' mnemonic ('/' written '-':
   cmp-eq, bt-s) with a tag for each operand, joined by '.': i (#imm), n m
   (Rn Rm), r0, d (a branch target), atn atm (@Rn @Rm), pin pim (@Rn+
   @Rm+), pdn pdm (@-Rn @-Rm), dispn dispm (@(disp,Rn)), r0n r0m
   (@(R0,Rn)), dispgbr (@(disp,GBR)), r0gbr (@(R0,GBR)), disppc
   (@(disp,PC)), bank (Rn_BANK), the control registers by name (sr gbr
   vbr ssr spc sgr dbr mach macl pr), frn frm drn drm xdn xdm fvn fvm
   xmtrx fr0 fpul fpscr for the FPU. Two keys that would get one name get
   -2, -3 ... in table order.

   Targets. NAME is a model (src/isa/sh/model), ARCH one of binutils' arch
   sets (sh1 sh2 sh2e sh-dsp sh3 sh3-nommu sh3e sh4 sh4-nofpu sh4a ...). An
   entry is in a target when binutils' own test, SH_MERGE_ARCH_SET_VALID,
   holds for the entry's arch and the target's: a base architecture, an
   MMU kind and a coprocessor kind in common. The 32-bit SH-2A entries
   (arch_op32) are left out.

   One encoding per key (match, mask) and target: the first entry of the
   table in the target names it. The other entries of the key in the
   target are its other spellings, which FPSCR.PR or FPSCR.SZ choose at
   run time (fadd FRm,FRn and fadd DRm,DRn) or which are aliases (bt.s,
   bt/s): :also lists them. A key whose targets choose different first
   entries is written once per entry, each with its targets in :in.

   The output depends only on the table, so a rerun gives identical bytes. */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DEFINE_TABLE
#include "sh-opc.h"

static void die(const char *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	fprintf(stderr, "shgen: ");
	vfprintf(stderr, fmt, ap);
	fprintf(stderr, "\n");
	va_end(ap);
	exit(1);
}

/* ---- targets ---------------------------------------------------------- */

static const struct {
	const char *name;
	unsigned int arch;
} arch_names[] = {
	{"sh1", arch_sh1},
	{"sh2", arch_sh2},
	{"sh2e", arch_sh2e},
	{"sh-dsp", arch_sh_dsp},
	{"sh2a", arch_sh2a},
	{"sh2a-nofpu", arch_sh2a_nofpu},
	{"sh3-nommu", arch_sh3_nommu},
	{"sh3", arch_sh3},
	{"sh3e", arch_sh3e},
	{"sh3-dsp", arch_sh3_dsp},
	{"sh4", arch_sh4},
	{"sh4-nofpu", arch_sh4_nofpu},
	{"sh4-nommu-nofpu", arch_sh4_nommu_nofpu},
	{"sh4a", arch_sh4a},
	{"sh4a-nofpu", arch_sh4a_nofpu},
	{"sh4al-dsp", arch_sh4al_dsp},
};

struct target {
	char name[32];
	unsigned int arch;
};

static struct target targets[16];
static int ntargets;

static void parse_target(const char *s)
{
	const char *colon = strchr(s, ':');
	size_t i;
	if (!colon || colon == s || (size_t)(colon - s) >= sizeof targets[0].name || ntargets == 16)
		die("bad target %s (NAME:ARCH)", s);
	memcpy(targets[ntargets].name, s, (size_t)(colon - s));
	targets[ntargets].name[colon - s] = 0;
	for (i = 0; i < sizeof arch_names / sizeof arch_names[0]; i++)
		if (strcmp(arch_names[i].name, colon + 1) == 0) {
			targets[ntargets++].arch = arch_names[i].arch;
			return;
		}
	die("unknown arch %s", colon + 1);
}

/* ---- one entry -------------------------------------------------------- */

struct entry {
	const sh_opcode_info *op;
	unsigned int match, mask;
	char enc[128];   /* definsn's notation */
	char tags[96];   /* the operand tags, '.'-joined */
	char syntax[96]; /* the assembler's text */
};

static int nentries;
static struct entry *entries;

/* append to a fixed buffer */
static void cat(char *buf, size_t size, const char *fmt, ...)
{
	size_t n = strlen(buf);
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(buf + n, size - n, fmt, ap);
	va_end(ap);
}

/* the field text and width (in nibbles) of a nibble kind; NULL when the
   kind is not one of a 16-bit CPU instruction */
static const char *nibble_field(sh_nibble_type k, int *nibs)
{
	*nibs = 1;
	switch (k) {
	case REG_N: return "n:4";
	case REG_M: return "m:4";
	case REG_N_D: return "dn:3 0";
	case REG_NM: return "vn:2 vm:2";
	case REG_N_B01: return "vn:2 01";
	case REG_B: return "1 b:3";
	case IMM0_4: case IMM0_4BY2: case IMM0_4BY4:
	case IMM1_4: case IMM1_4BY2: case IMM1_4BY4: return "d:4";
	case IMM0_8S: case IMM0_8U: case IMM1_8: *nibs = 2; return "i:8";
	case IMM0_8BY2: case IMM0_8BY4: case IMM1_8BY2: case IMM1_8BY4:
	case PCRELIMM_8BY2: case PCRELIMM_8BY4: case BRANCH_8: *nibs = 2; return "d:8";
	case BRANCH_12: *nibs = 3; return "d:12";
	default: return NULL;
	}
}

static const char *arg_tag(sh_arg_type a, const char **syntax)
{
	switch (a) {
	case A_IMM: *syntax = "#imm"; return "i";
	case A_REG_N: *syntax = "Rn"; return "n";
	case A_REG_M: *syntax = "Rm"; return "m";
	case A_R0: *syntax = "R0"; return "r0";
	case A_BDISP12: case A_BDISP8: *syntax = "label"; return "d";
	case A_IND_N: *syntax = "@Rn"; return "atn";
	case A_IND_M: *syntax = "@Rm"; return "atm";
	case A_INC_N: *syntax = "@Rn+"; return "pin";
	case A_INC_M: *syntax = "@Rm+"; return "pim";
	case A_DEC_N: *syntax = "@-Rn"; return "pdn";
	case A_DEC_M: *syntax = "@-Rm"; return "pdm";
	case A_DISP_REG_N: *syntax = "@(disp,Rn)"; return "dispn";
	case A_DISP_REG_M: *syntax = "@(disp,Rm)"; return "dispm";
	case A_IND_R0_REG_N: *syntax = "@(R0,Rn)"; return "r0n";
	case A_IND_R0_REG_M: *syntax = "@(R0,Rm)"; return "r0m";
	case A_DISP_GBR: *syntax = "@(disp,GBR)"; return "dispgbr";
	case A_R0_GBR: *syntax = "@(R0,GBR)"; return "r0gbr";
	case A_DISP_PC: *syntax = "@(disp,PC)"; return "disppc";
	case A_REG_B: *syntax = "Rb_BANK"; return "bank";
	case A_SR: *syntax = "SR"; return "sr";
	case A_GBR: *syntax = "GBR"; return "gbr";
	case A_VBR: *syntax = "VBR"; return "vbr";
	case A_SSR: *syntax = "SSR"; return "ssr";
	case A_SPC: *syntax = "SPC"; return "spc";
	case A_SGR: *syntax = "SGR"; return "sgr";
	case A_DBR: *syntax = "DBR"; return "dbr";
	case A_MACH: *syntax = "MACH"; return "mach";
	case A_MACL: *syntax = "MACL"; return "macl";
	case A_PR: *syntax = "PR"; return "pr";
	case F_REG_N: *syntax = "FRn"; return "frn";
	case F_REG_M: *syntax = "FRm"; return "frm";
	case D_REG_N: *syntax = "DRn"; return "drn";
	case D_REG_M: *syntax = "DRm"; return "drm";
	case DX_REG_N: *syntax = "XDn"; return "xdn";
	case DX_REG_M: *syntax = "XDm"; return "xdm";
	case V_REG_N: *syntax = "FVn"; return "fvn";
	case V_REG_M: *syntax = "FVm"; return "fvm";
	case XMTRX_M4: *syntax = "XMTRX"; return "xmtrx";
	case F_FR0: *syntax = "FR0"; return "fr0";
	case FPUL_N: case FPUL_M: *syntax = "FPUL"; return "fpul";
	case FPSCR_N: case FPSCR_M: *syntax = "FPSCR"; return "fpscr";
	default: return NULL;
	}
}

/* -> 1 when the entry is a 16-bit instruction this generator reads */
static int build(struct entry *e, const sh_opcode_info *op)
{
	int k, pos = 16, a;
	char mn[32];
	e->op = op;
	e->match = e->mask = 0;
	e->enc[0] = e->tags[0] = e->syntax[0] = 0;
	if (op->arch & arch_op32)
		return 0;
	for (k = 0; k < 9 && pos > 0; k++) {
		sh_nibble_type t = op->nibbles[k];
		int nibs;
		const char *f;
		if (t <= HEX_F) {
			int b;
			pos -= 4;
			e->match |= (unsigned int)t << pos;
			e->mask |= 0xFu << pos;
			for (b = 3; b >= 0; b--)
				cat(e->enc, sizeof e->enc, "%c", ((t >> b) & 1) ? '1' : '0');
			cat(e->enc, sizeof e->enc, " ");
			continue;
		}
		f = nibble_field(t, &nibs);
		if (!f)
			return 0;
		pos -= 4 * nibs;
		if (t == REG_N_D)
			e->mask |= 1u << pos;
		else if (t == REG_N_B01) {
			e->mask |= 3u << pos;
			e->match |= 1u << pos;
		} else if (t == REG_B) {
			e->mask |= 8u << pos;
			e->match |= 8u << pos;
		}
		cat(e->enc, sizeof e->enc, "%s ", f);
	}
	if (pos != 0)
		die("%s: %d bits", op->name, 16 - pos);
	e->enc[strlen(e->enc) - 1] = 0;
	/* the name and the assembler text */
	snprintf(mn, sizeof mn, "%s", op->name);
	for (k = 0; mn[k]; k++)
		if (mn[k] == '/')
			mn[k] = '-';
	snprintf(e->syntax, sizeof e->syntax, "%s", op->name);
	for (a = 0; a < 4 && op->arg[a] != A_END; a++) {
		const char *syn, *tag = arg_tag(op->arg[a], &syn);
		if (!tag)
			return 0;
		cat(e->tags, sizeof e->tags, "%s%s", a ? "." : "", tag);
		cat(e->syntax, sizeof e->syntax, "%s%s", a ? "," : " ", syn);
	}
	return 1;
}

static int in_target(const struct entry *e, const struct target *t)
{
	return SH_MERGE_ARCH_SET_VALID(e->op->arch, t->arch);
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
	int i, j, t, n;
	int *chosen, *done, *owner;
	char (*names)[64];
	int nnames = 0;

	for (i = 1; i < argc; i++) {
		if (strcmp(argv[i], "-v") == 0 && i + 1 < argc)
			version = argv[++i];
		else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc)
			outpath = argv[++i];
		else if (strcmp(argv[i], "-t") == 0 && i + 1 < argc)
			parse_target(argv[++i]);
		else
			die("usage: shgen -v VERSION -o FILE -t NAME:ARCH ...");
	}
	if (!version || !outpath || ntargets == 0)
		die("usage: shgen -v VERSION -o FILE -t NAME:ARCH ...");

	for (n = 0; sh_table[n].name; n++)
		;
	entries = calloc((size_t)n, sizeof *entries);
	if (!entries)
		die("out of memory");
	for (i = 0; i < n; i++) {
		struct entry e;
		int used = 0;
		if (!build(&e, &sh_table[i]))
			continue;
		for (t = 0; t < ntargets; t++)
			if (in_target(&e, &targets[t]))
				used = 1;
		if (used)
			entries[nentries++] = e;
	}
	/* an entry of a target that the generator cannot read is an error */
	for (i = 0; i < n; i++) {
		struct entry e;
		if (sh_table[i].arch & arch_op32)
			continue;
		e.op = &sh_table[i];
		for (t = 0; t < ntargets; t++)
			if (in_target(&e, &targets[t]) && !build(&e, &sh_table[i]))
				die("%s (table entry %d) in target %s: an operand shgen does not read",
				    sh_table[i].name, i, targets[t].name);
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
	fprintf(out, ";;;; opcodes.lisp - SuperH instruction encodings (generated, do not edit).\n");
	fprintf(out, ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n;;;;\n");
	fprintf(out, ";;;; GENERATED by tools/shgen (shgen) from GNU binutils %s, opcodes/sh-opc.h\n", version);
	fprintf(out, ";;;; (GPL-3.0-or-later) [BINUTILS], for the targets");
	for (t = 0; t < ntargets; t++)
		fprintf(out, " %s", targets[t].name);
	fprintf(out, ".\n;;;; Do not edit: build with -DXSPE_REGEN=ON and run the target sh-regen\n");
	fprintf(out, ";;;; (src/isa/sh/README.md). Each line: the instruction word MSB first\n");
	fprintf(out, ";;;; (tools/shgen/shgen.c gives the field names), the models that have the\n");
	fprintf(out, ";;;; encoding, binutils' syntax, and the other spellings of the same word.\n\n");
	fprintf(out, "(in-package :isa.sh)\n\n");

	for (i = 0; i < nentries; i++) {
		int seen[16], nseen = 0, s;
		if (done[i])
			continue;
		for (j = i; j < nentries; j++)
			if (entries[j].match == entries[i].match && entries[j].mask == entries[i].mask)
				done[j] = 1;
		/* the distinct first entries of this key, in target order */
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
				if (seen[s] == c)
					break;
			if (s == nseen)
				seen[nseen++] = c;
		}
		for (s = 0; s < nseen; s++) {
			const struct entry *e = &entries[seen[s]];
			char name[64], mn[32];
			int k, dup = 1, first = 1, also = 0;
			snprintf(mn, sizeof mn, "%s", e->op->name);
			for (k = 0; mn[k]; k++)
				if (mn[k] == '/')
					mn[k] = '-';
			snprintf(name, sizeof name, "%s%s%s", mn, e->tags[0] ? "." : "", e->tags);
			for (;;) {
				char cand[64];
				int clash = 0;
				if (dup == 1)
					snprintf(cand, sizeof cand, "%s", name);
				else
					snprintf(cand, sizeof cand, "%s-%d", name, dup);
				for (k = 0; k < nnames; k++)
					if (strcmp(names[k], cand) == 0 && owner[k] != seen[s])
						clash = 1;
				if (!clash) {
					snprintf(name, sizeof name, "%s", cand);
					break;
				}
				dup++;
			}
			owner[nnames] = seen[s];
			snprintf(names[nnames++], sizeof names[0], "%s", name);
			fprintf(out, "(defshenc %s \"%s\" :in (", name, e->enc);
			for (t = 0; t < ntargets; t++) {
				int c = -1;
				for (j = i; j < nentries; j++)
					if (chosen[t * nentries + j] >= 0 && entries[j].match == e->match
					    && entries[j].mask == e->mask) {
						c = j;
						break;
					}
				if (c == seen[s]) {
					fprintf(out, "%s:%s", first ? "" : " ", targets[t].name);
					first = 0;
				}
			}
			fprintf(out, ")\n  :syntax ");
			lisp_string(out, e->syntax);
			/* the other spellings of the key in these targets */
			for (j = 0; j < nentries; j++) {
				int any = 0;
				if (j == seen[s] || entries[j].match != e->match || entries[j].mask != e->mask)
					continue;
				for (t = 0; t < ntargets; t++) {
					int c = -1, m;
					for (m = i; m < nentries; m++)
						if (chosen[t * nentries + m] >= 0 && entries[m].match == e->match
						    && entries[m].mask == e->mask) {
							c = m;
							break;
						}
					if (c == seen[s] && in_target(&entries[j], &targets[t]))
						any = 1;
				}
				if (!any)
					continue;
				fprintf(out, also ? " " : "\n  :also (");
				lisp_string(out, entries[j].syntax);
				also = 1;
			}
			fprintf(out, "%s)\n", also ? ")" : "");
		}
	}
	if (fclose(out) != 0)
		die("cannot write %s", outpath);
	return 0;
}
