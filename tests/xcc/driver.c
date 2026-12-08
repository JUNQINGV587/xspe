/* SPDX-License-Identifier: GPL-3.0-or-later */
/* a tests/xcc program built by the C compiler of the build: check(k) for each
 * k, printed as tests/xcc/runfile.lisp prints what the C bitcode's interpreter
 * gives, against the same golden file */
#include <inttypes.h>
#include <stdio.h>

uint64_t check(int k);
#ifndef NCHECK
extern const int ncheck;
#define NCHECK ncheck
#endif

int
main(void)
{
	int k;

	for (k = 0; k < NCHECK; k++)
		printf("check %d %016" PRIX64 "\n", k, check(k));
	return 0;
}
