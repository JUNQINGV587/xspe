/* SPDX-License-Identifier: GPL-3.0-or-later
   voyager.h: Voyager 1 in 3D for the Welcome tab, drawn by the CPU into the GUI's picture (no GL). */
#ifndef GUI_VOYAGER_H
#define GUI_VOYAGER_H

#include "draw.h"

/* the spacecraft turned by ANGLE radians about its vertical axis, filling R of C, on a field of stars */
void voyager_draw(Canvas *c, Rect r, double angle);

#endif
