/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's -D and -I: WIDTH and FLAG come from the command line,
 * options.h from the directory -I names */
#include "options.h"

int
width(void)
{
	return WIDTH * 10 + FLAG + FROM_HEADER * 100;
}
