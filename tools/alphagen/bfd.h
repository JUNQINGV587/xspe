/* SPDX-License-Identifier: GPL-3.0-or-later */
/* bfd.h - what binutils' opcodes/alpha-opc.c needs of BFD's generated
   bfd.h to compile its table (plain data) for alphagen: the two
   relocation numbers its operand table names. alphagen reads no
   relocation, so their values are only distinct numbers. */
#ifndef ALPHAGEN_BFD_H
#define ALPHAGEN_BFD_H
enum { BFD_RELOC_23_PCREL_S2 = 1, BFD_RELOC_ALPHA_HINT = 2 };
#endif
