/* SPDX-License-Identifier: GPL-3.0-or-later
   asmhl.h: the Compiler Explorer's colours for a line of assembly, guest or host. */
#ifndef GUI_ASMHL_H
#define GUI_ASMHL_H

#include <stdint.h>

/* a colour for each of the N characters of LINE into col, and 1 into bold where the font is bold */
void asm_colour(const char *line, int n, uint32_t *col, unsigned char *bold);

#endif
