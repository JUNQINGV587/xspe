/* SPDX-License-Identifier: GPL-3.0-or-later */
/* ppcgen: the Gekko's paired-single encodings of GNU binutils' PowerPC opcode table as Lisp for src/isa/ppc/gen.

   ppcgen -v VERSION -o FILE

   is linked with binutils' opcodes/ppc-opc.c (GPL-3.0-or-later), compiled
   as it is (a stand-in config.h is all it needs), and walks its tables,
   powerpc_opcodes and powerpc_operands, rather than parse them: the masks,
   opcodes and operand fields are the values binutils' assembler and
   disassembler use. It writes FILE: one

     (defppcenc ps_add "000100 frt:5 fra:5 frb:5 ..... 10101 rc:1" :args (frt fra frb))

   per machine instruction of PPC_OPCODE_PPCPS (extended mnemonics, marked
   EXT, left out), the paired singles of the 750CL
   and the Gekko (ps_*, psq_l, psq_st and their forms, dcbz_l), ENCODING
   being the word MSB first in the notation of definsn (src/core/isa.lisp):
   runs of 0/1 for the bits of the entry's mask, name:width for an operand
   field, '.' for bits neither fixed nor an operand. :args are the operand
   fields in assembler order. An entry named NAME. (the record form) is
   folded into NAME's as the field rc:1 when the two differ only in bit 0;
   one with no such partner is an error.

   Operand fields are named by what binutils says they are: an FPR at bit
   21, 16, 11 or 6 is frt, fra, frb or frc; a GPR at 21, 16 or 11 is rt, ra
   or rb; a CR field at 23 is bf; the quantized loads' and stores' own are
   d (12 bits at 0, signed), w (1 bit at 15 or 10) and i (3 bits at 12 or
   7). Any other operand stops the generator with its place, so a new
   binutils with another operand is said, not guessed.

   The output depends only on the tables, so a rerun gives identical bytes. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "opcode/ppc.h"

static void die(const char *what, const char *name)
{
    fprintf(stderr, "ppcgen: %s: %s\n", name, what);
    exit(1);
}

/* the name of operand O (an index into powerpc_operands) of NAME, or a stop */
static const char *field_name(const char *name, ppc_opindex_t o)
{
    const struct powerpc_operand *op = &powerpc_operands[o];
    unsigned long f = op->flags;
    if (op->shift < 0)
        die("an operand that is shifted right", name);
    if (f & PPC_OPERAND_FPR) {
        if (op->bitm != 0x1f)
            die("an FPR operand wider or narrower than 5 bits", name);
        switch (op->shift) {
        case 21: return "frt";
        case 16: return "fra";
        case 11: return "frb";
        case 6: return "frc";
        }
    } else if (f & (PPC_OPERAND_GPR | PPC_OPERAND_GPR_0)) {
        if (op->bitm != 0x1f)
            die("a GPR operand wider or narrower than 5 bits", name);
        switch (op->shift) {
        case 21: return "rt";
        case 16: return "ra";
        case 11: return "rb";
        }
    } else if (f & PPC_OPERAND_CR_REG) {
        if (op->bitm == 0x7 && op->shift == 23)
            return "bf";
    } else if (op->bitm == 0xfff && op->shift == 0 && (f & PPC_OPERAND_SIGNED)) {
        return "d";
    } else if (op->bitm == 0x1 && (op->shift == 15 || op->shift == 10)) {
        return "w";
    } else if (op->bitm == 0x7 && (op->shift == 12 || op->shift == 7)) {
        return "i";
    }
    fprintf(stderr, "ppcgen: %s: an operand ppcgen does not name: bitm %#" PRIx64 " shift %d flags %#lx\n",
            name, op->bitm, op->shift, f);
    exit(1);
}

static int popcount32(uint32_t v)
{
    int n = 0;
    for (; v; v &= v - 1)
        n++;
    return n;
}

/* ENC (33 bytes or more) <- the encoding string of E; ARGS <- its operand names; rc: bit 0 is rc:1 */
static void encode(const struct powerpc_opcode *e, int rc, char *enc, size_t encn, char *args, size_t argsn)
{
    const char *field[32] = {0};    /* the field covering each bit, MSB-0 */
    uint32_t mask = (uint32_t)e->mask, opc = (uint32_t)e->opcode;
    args[0] = 0;
    for (int k = 0; k < 8 && e->operands[k]; k++) {
        const struct powerpc_operand *op = &powerpc_operands[e->operands[k]];
        const char *n = field_name(e->name, e->operands[k]);
        uint32_t bits = (uint32_t)(op->bitm << op->shift);
        if (bits & mask)
            die("an operand over the opcode's fixed bits", e->name);
        for (int b = 0; b < 32; b++)
            if (bits & (UINT32_C(1) << (31 - b))) {
                if (field[b])
                    die("two operands over one bit", e->name);
                field[b] = n;
            }
        if (strlen(args) + strlen(n) + 2 > argsn)
            die("too many operands", e->name);
        if (args[0])
            strcat(args, " ");
        strcat(args, n);
    }
    if (rc) {
        if (field[31])
            die("rc over an operand", e->name);
        field[31] = "rc";
        mask &= ~UINT32_C(1);
    }
    size_t at = 0;
    for (int b = 0; b < 32;) {
        if (at + 12 > encn)
            die("an encoding too long", e->name);
        if (b > 0)
            enc[at++] = ' ';
        if (field[b]) {
            int w = 1;
            while (b + w < 32 && field[b + w] == field[b])
                w++;
            at += (size_t)snprintf(enc + at, encn - at, "%s:%d", field[b], w);
            b += w;
        } else {
            /* a run of fixed and free bits up to the next field */
            while (b < 32 && !field[b]) {
                uint32_t bit = UINT32_C(1) << (31 - b);
                enc[at++] = (mask & bit) ? ((opc & bit) ? '1' : '0') : '.';
                b++;
            }
        }
    }
    enc[at] = 0;
}

int main(int argc, char **argv)
{
    const char *version = NULL, *out = NULL;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-v") && i + 1 < argc)
            version = argv[++i];
        else if (!strcmp(argv[i], "-o") && i + 1 < argc)
            out = argv[++i];
        else {
            fprintf(stderr, "ppcgen: unknown argument %s (usage: ppcgen -v VERSION -o FILE)\n", argv[i]);
            return 2;
        }
    }
    if (!version || !out) {
        fprintf(stderr, "ppcgen: usage: ppcgen -v VERSION -o FILE\n");
        return 2;
    }
    FILE *f = fopen(out, "w");
    if (!f) {
        perror(out);
        return 1;
    }
    fprintf(f, ";;;; ps.lisp - the Gekko's paired-single encodings (generated, do not edit).\n"
               ";;;; SPDX-License-Identifier: GPL-3.0-or-later\n"
               ";;;;\n"
               ";;;; GENERATED by tools/ppcgen (ppcgen) from GNU binutils %s, opcodes/ppc-opc.c\n"
               ";;;; (GPL-3.0-or-later): the entries of PPC_OPCODE_PPCPS. Do not edit: build with\n"
               ";;;; -DXSPE_REGEN=ON and run the target ppc-regen (src/isa/ppc/README.md).\n\n"
               "(in-package :isa.ppc)\n\n",
            version);
    unsigned int n = 0;
    for (unsigned int i = 0; i < powerpc_num_opcodes; i++) {
        const struct powerpc_opcode *e = &powerpc_opcodes[i];
        /* the machine instructions alone: an extended mnemonic (EXT, PPC_OPCODE_RAW in the
           deprecated column: mfgqr) is another spelling of one */
        if (!(e->flags & PPC_OPCODE_PPCPS) || (e->deprecated & PPC_OPCODE_RAW))
            continue;
        size_t len = strlen(e->name);
        int rc = 0;
        if (e->name[len - 1] == '.') {
            /* the record form: folded into its partner, which must be there */
            int found = 0;
            for (unsigned int j = 0; j < powerpc_num_opcodes && !found; j++) {
                const struct powerpc_opcode *p = &powerpc_opcodes[j];
                found = (p->flags & PPC_OPCODE_PPCPS) && !(p->deprecated & PPC_OPCODE_RAW) && strlen(p->name) == len - 1
                        && !strncmp(p->name, e->name, len - 1) && p->mask == e->mask && (p->mask & 1)
                        && p->opcode == (e->opcode & ~UINT64_C(1)) && (e->opcode & 1);
            }
            if (!found)
                die("a record form with no plain form to fold into", e->name);
            continue;
        }
        /* a plain form with a record form beside it takes rc:1 */
        for (unsigned int j = 0; j < powerpc_num_opcodes; j++) {
            const struct powerpc_opcode *p = &powerpc_opcodes[j];
            if ((p->flags & PPC_OPCODE_PPCPS) && strlen(p->name) == len + 1 && p->name[len] == '.'
                && !strncmp(p->name, e->name, len) && p->mask == e->mask && p->opcode == (e->opcode | 1)
                && (e->mask & 1) && !(e->opcode & 1))
                rc = 1;
        }
        if (popcount32((uint32_t)e->mask) == 0 || (e->mask >> 32) != 0)
            die("not a 32-bit encoding", e->name);
        char enc[200], args[100];
        encode(e, rc, enc, sizeof enc, args, sizeof args);
        fprintf(f, "(defppcenc %s \"%s\" :args (%s))\n", e->name, enc, args);
        n++;
    }
    if (fclose(f) != 0) {
        perror(out);
        return 1;
    }
    fprintf(stderr, "ppcgen: %u encodings of PPC_OPCODE_PPCPS written to %s\n", n, out);
    return 0;
}
