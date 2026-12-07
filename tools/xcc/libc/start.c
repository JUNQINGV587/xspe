/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * start.c: a program's start ([C23] 5.1.2.3.2), xcc's C library: its
 * arguments from the bitcode's sys call (arg), main, then exit with what main
 * gives. Only a program with a main takes this file.
 */
#include <stdint.h>
#include <stdlib.h>
#include <xcc/sys.h>

int main(int argc, char **argv);

/* the program's start: its arguments from the sys call, main, then exit */
void
__xcc_start(void)
{
	static char *none[1];
	char **argv = none;
	int argc = 0, i;

	while (__xcc_sys(XCC_SYS_ARG, argc, 0, 0, 0, 0, 0) >= 0)
		argc++;
	if (argc > 0 && (argv = calloc((size_t)argc + 1, sizeof *argv)) != NULL) {
		for (i = 0; i < argc; i++) {
			long long len = __xcc_sys(XCC_SYS_ARG, i, 0, 0, 0, 0, 0);

			argv[i] = malloc((size_t)len + 1);
			if (argv[i])
				__xcc_sys(XCC_SYS_ARG, i, (long long)(uintptr_t)argv[i], len + 1, 0, 0, 0);
		}
	} else {
		argv = none;
	}
	exit(main(argc, argv));
}
