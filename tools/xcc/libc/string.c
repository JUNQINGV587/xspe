/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * string.c: <string.h> ([C23] 7.26), xcc's C library. It is compiled into
 * the program with it (tools/xcc/libc/README.md): plain C, a byte at a time,
 * which the solver's plans make fast where it can.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>

void *
memcpy(void *restrict d, const void *restrict s, size_t n)
{
	unsigned char *dp = d;
	const unsigned char *sp = s;

	while (n--)
		*dp++ = *sp++;
	return d;
}

/* the bytes as they were before the copy, whichever way the two overlap */
void *
memmove(void *d, const void *s, size_t n)
{
	unsigned char *dp = d;
	const unsigned char *sp = s;

	if ((uintptr_t)dp - (uintptr_t)sp >= n) {
		while (n--)
			*dp++ = *sp++;
	} else {
		while (n--)
			dp[n] = sp[n];
	}
	return d;
}

void *
memset(void *d, int c, size_t n)
{
	unsigned char *dp = d;

	while (n--)
		*dp++ = (unsigned char)c;
	return d;
}

int
memcmp(const void *a, const void *b, size_t n)
{
	const unsigned char *ap = a, *bp = b;

	for (; n; n--, ap++, bp++)
		if (*ap != *bp)
			return *ap - *bp;
	return 0;
}

void *
memchr(const void *s, int c, size_t n)
{
	const unsigned char *sp = s;

	for (; n; n--, sp++)
		if (*sp == (unsigned char)c)
			return (void *)sp;
	return NULL;
}

void *
memmem(const void *h, size_t hn, const void *n, size_t nn)
{
	const unsigned char *hp = h;
	size_t i;

	if (nn == 0)
		return (void *)h;
	for (i = 0; i + nn <= hn; i++)
		if (hp[i] == *(const unsigned char *)n && memcmp(hp + i, n, nn) == 0)
			return (void *)(hp + i);
	return NULL;
}

size_t
strlen(const char *s)
{
	const char *p = s;

	while (*p)
		p++;
	return (size_t)(p - s);
}

size_t
strnlen(const char *s, size_t n)
{
	size_t i = 0;

	while (i < n && s[i])
		i++;
	return i;
}

/* as unsigned chars ([C23] 7.26.4) */
int
strcmp(const char *a, const char *b)
{
	const unsigned char *ap = (const unsigned char *)a, *bp = (const unsigned char *)b;

	while (*ap && *ap == *bp)
		ap++, bp++;
	return *ap - *bp;
}

int
strncmp(const char *a, const char *b, size_t n)
{
	const unsigned char *ap = (const unsigned char *)a, *bp = (const unsigned char *)b;

	for (; n; n--, ap++, bp++) {
		if (*ap != *bp)
			return *ap - *bp;
		if (*ap == 0)
			return 0;
	}
	return 0;
}

/* the "C" locale's collation is strcmp's */
int
strcoll(const char *a, const char *b)
{
	return strcmp(a, b);
}

char *
strcpy(char *restrict d, const char *restrict s)
{
	char *p = d;

	while ((*p++ = *s++) != 0)
		;
	return d;
}

/* n bytes: the string, then zeros */
char *
strncpy(char *restrict d, const char *restrict s, size_t n)
{
	size_t i = 0;

	for (; i < n && s[i]; i++)
		d[i] = s[i];
	for (; i < n; i++)
		d[i] = 0;
	return d;
}

char *
strcat(char *restrict d, const char *restrict s)
{
	strcpy(d + strlen(d), s);
	return d;
}

char *
strncat(char *restrict d, const char *restrict s, size_t n)
{
	char *p = d + strlen(d);

	while (n-- && *s)
		*p++ = *s++;
	*p = 0;
	return d;
}

/* the terminating zero is part of the string: strchr(s, 0) finds it */
char *
strchr(const char *s, int c)
{
	for (;; s++) {
		if (*s == (char)c)
			return (char *)s;
		if (*s == 0)
			return NULL;
	}
}

char *
strrchr(const char *s, int c)
{
	const char *last = NULL;

	for (;; s++) {
		if (*s == (char)c)
			last = s;
		if (*s == 0)
			return (char *)last;
	}
}

char *
strstr(const char *h, const char *n)
{
	size_t nn = strlen(n);

	for (; *h; h++)
		if (strncmp(h, n, nn) == 0)
			return (char *)h;
	return nn == 0 ? (char *)h : NULL;
}

size_t
strspn(const char *s, const char *a)
{
	size_t i = 0;

	while (s[i] && strchr(a, s[i]))
		i++;
	return i;
}

size_t
strcspn(const char *s, const char *r)
{
	size_t i = 0;

	while (s[i] && !strchr(r, s[i]))
		i++;
	return i;
}

char *
strpbrk(const char *s, const char *a)
{
	s += strcspn(s, a);
	return *s ? (char *)s : NULL;
}

char *
strtok_r(char *restrict s, const char *restrict d, char **restrict save)
{
	char *end;

	if (s == NULL)
		s = *save;
	s += strspn(s, d);
	if (*s == 0) {
		*save = s;
		return NULL;
	}
	end = s + strcspn(s, d);
	if (*end) {
		*end = 0;
		*save = end + 1;
	} else {
		*save = end;
	}
	return s;
}

char *
strtok(char *restrict s, const char *restrict d)
{
	static char *save;

	return strtok_r(s, d, &save);
}
