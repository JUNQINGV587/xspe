/* Lowering of the static runtime subset to C99 (filled in by later steps).
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#include "lisp.h"

void lower_init(void) {}
void lower_note_toplevel(L form) { (void)form; }
