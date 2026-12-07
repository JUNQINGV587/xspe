/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc lowers this with -k: the names no file defines are listed (also
 * given twice, as two files, it is refused: shared is defined in both) */
int missing(int v);
extern int nowhere;
int shared = 1;

int
use(void)
{
	return missing(nowhere) + shared;
}
