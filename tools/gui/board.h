/* SPDX-License-Identifier: GPL-3.0-or-later
   board.h: the Kit manager's picture of a machine's board (board.c). */
#ifndef GUI_BOARD_H
#define GUI_BOARD_H

#include "draw.h"
#include "mach.h"

/* the board of P's machine with its parts, into R (P NULL: the board alone) */
void board_draw(Canvas *c, Rect r, const MachParts *p);

#endif
