/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * sys.c: what xcc's C library asks of the system, through the bitcode's sys
 * call (src/isa/cbc/sys.lisp, <xcc/sys.h>): memory pages for malloc, the end
 * of the program and its handlers ([C23] 7.24.4), the process's id.
 */
#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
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

/* the end without the handlers: a status of 134, as a host's SIGABRT gives */
void
abort(void)
{
	fputs("abort\n", stderr);
	_Exit(134);
}

int
clock_gettime(clockid_t c, struct timespec *t)
{
	uint64_t ts[2];
	long long r = __xcc_sys(XCC_SYS_CLOCK, c == CLOCK_REALTIME ? 0 : 1, (long long)(uintptr_t)ts, 0, 0, 0, 0);

	if (r < 0) {
		errno = (int)-r;
		return -1;
	}
	t->tv_sec = (time_t)ts[0];
	t->tv_nsec = (long)ts[1];
	return 0;
}

#define ENV_MAX 64

/* each name asked, its value kept: the pointer getenv gives stays valid */
static struct {
	char *name[ENV_MAX], *value[ENV_MAX];
	int n;
} g_env;

char *
getenv(const char *name)
{
	long long len;
	char *v;
	int i;

	for (i = 0; i < g_env.n; i++)
		if (strcmp(g_env.name[i], name) == 0)
			return g_env.value[i];
	len = __xcc_sys(XCC_SYS_ENV, (long long)(uintptr_t)name, 0, 0, 0, 0, 0);
	if (len < 0)
		return NULL;
	v = malloc((size_t)len + 1);
	if (v == NULL || __xcc_sys(XCC_SYS_ENV, (long long)(uintptr_t)name, (long long)(uintptr_t)v, len + 1, 0, 0, 0) != len)
		return NULL;
	if (g_env.n < ENV_MAX) {
		g_env.name[g_env.n] = malloc(strlen(name) + 1);
		if (g_env.name[g_env.n]) {
			strcpy(g_env.name[g_env.n], name);
			g_env.value[g_env.n++] = v;
		}
	}
	return v;
}
