/* lpc driver.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 *   lpc --read FILE...            print every form read (reader tests)
 *   lpc --eval [-L DIR] FILE...   load the prelude from DIR, then evaluate the
 *                                 files (evaluator tests, compared with ECL)
 */
#include "lisp.h"

#include <stdlib.h>
#include <string.h>

void lisp_init_symbols(void);
void eval_prims_init(void);

static void usage(void)
{
	fputs("usage: lpc --read FILE...\n"
	      "       lpc --eval [-L LISPDIR] FILE...\n", stderr);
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
	if (!strcmp(argv[1], "--eval")) {
		const char *lib = LPC_DEFAULT_LISPDIR;
		char path[4096];
		i = 2;
		if (i + 1 < argc && !strcmp(argv[i], "-L")) {
			lib = argv[i + 1];
			i += 2;
		}
		eval_init();
		builtins_init();
		eval_prims_init();
		lower_init();
		snprintf(path, sizeof path, "%s/lpc/prelude.lisp", lib);
		load_file(path);
		for (; i < argc; i++)
			load_file(argv[i]);
		fflush(stdout);
		return 0;
	}
	usage();
	return 2;
}
