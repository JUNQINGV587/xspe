/* SPDX-License-Identifier: GPL-3.0-or-later */
/* gfx10.c: gcngen --family gfx10, RDNA's opcode tables (src/isa/rdna/gen/<model>.lisp) */
#ifndef GCNGEN_GFX10_H
#define GCNGEN_GFX10_H
int gfx10_main(const char* text, const char* sha, const char* dir, const char* model, int sem);
#endif
