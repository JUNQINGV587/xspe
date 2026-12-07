/* SPDX-License-Identifier: GPL-3.0-or-later
   asmhl.h: the highlighters: the Compiler Explorer's colours for a line of assembly, guest or host, and the
   Viewer's for a line of Lisp. */
#ifndef GUI_ASMHL_H
#define GUI_ASMHL_H

#include <stdint.h>

/* a colour for each of the N characters of LINE into col, and 1 into bold where the font is bold */
void asm_colour(const char *line, int n, uint32_t *col, unsigned char *bold);
/* the same for a line of Lisp (the Viewer): comments, strings, keywords, numbers, a def-form's head and name */
void lisp_colour(const char *line, int n, uint32_t *col, unsigned char *bold);

#endif
