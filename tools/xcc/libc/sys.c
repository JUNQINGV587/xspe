/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * sys.c: what xcc's C library asks of the system, through the bitcode's sys
 * call (src/isa/cbc/sys.lisp, <xcc/sys.h>): memory pages for malloc, the end
 * of the program and its handlers ([C23] 7.24.4), the process's id.
 */
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <unistd.h>
#include <xcc/sys.h>

/* malloc.c's page source: n bytes of zeros aligned to 64 KiB, or NULL */
void *__xcc_pages(size_t n);
void __xcc_unpages(void *p, size_t n);

void *
__xcc_pages(size_t n)
{
	long long a = __xcc_sys(XCC_SYS_MAP, (long long)n, 0, 0, 0, 0, 0);

	return a < 0 ? NULL : (void *)(uintptr_t)a;
}

void
__xcc_unpages(void *p, size_t n)
{
	(void)__xcc_sys(XCC_SYS_UNMAP, (long long)(uintptr_t)p, (long long)n, 0, 0, 0, 0);
}

pid_t
getpid(void)
{
	return (pid_t)__xcc_sys(XCC_SYS_GETPID, 0, 0, 0, 0, 0, 0);
}

/* the program ends here, at once */
void
_Exit(int s)
{
	(void)__xcc_sys(XCC_SYS_EXIT, s, 0, 0, 0, 0, 0);
	for (;;)
		;
}

#define ATEXIT_MAX 32	/* C asks for at least 32 */

static struct {
	void (*fn[ATEXIT_MAX])(void);
	int n;
} g_exit;

int
atexit(void (*f)(void))
{
	if (g_exit.n == ATEXIT_MAX)
		return -1;
	g_exit.fn[g_exit.n++] = f;
	return 0;
}

/* stdio.c's, once a stream was written: what the streams hold, written */
void (*__xcc_at_exit_flush)(void);

/* the handlers, the last registered first, the streams flushed, then the end */
void
exit(int s)
{
	while (g_exit.n > 0)
		g_exit.fn[--g_exit.n]();
	if (__xcc_at_exit_flush)
		__xcc_at_exit_flush();
	_Exit(s);
}
