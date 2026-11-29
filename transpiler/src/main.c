/* lpc driver.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 *   lpc --read FILE...            print every form read (reader tests)
 */
#include "lisp.h"

#include <stdlib.h>
#include <string.h>

void lisp_init_symbols(void);

static void usage(void)
{
	fputs("usage: lpc --read FILE...\n", stderr);
	exit(2);
}

int main(int argc, char **argv)
{
	int i;
	jmp_buf top;
	if (argc < 2)
		usage();
	lisp_init_symbols();
	add_feature(":LPC");
	add_feature(":LISP-PS3");
	lpc_err_jmp = &top;
	if (setjmp(top)) {
		fprintf(stderr, "lpc: %s\n", lpc_err_msg);
		return 1;
	}
	if (!strcmp(argv[1], "--read")) {
		for (i = 2; i < argc; i++) {
			L forms = read_file(argv[i]);
			for (; CONSP(forms); forms = CDR(forms)) {
				prin1(stdout, CAR(forms));
				putchar('\n');
			}
		}
		return 0;
	}
	usage();
	return 2;
}
