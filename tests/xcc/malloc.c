/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xcc's C library's malloc, free, calloc and realloc (tools/xcc/libc/malloc.c):
 * answers that hold for any allocator (the bytes kept, the alignment C asks,
 * zeros from calloc, the errors), so the program built by the C compiler of
 * the build with the host's allocator gives the same (driver.c). Lowered with
 * the library, its pages come from __xcc_pages below, high in the
 * interpreter's memory (tests/xcc/runfile.lisp). */
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* the page source of the lowered program: fresh memory above 16 MiB, which
 * the interpreter's memory holds as zeros; the native build uses its own
 * allocator and never calls these */
static uintptr_t g_next = 0x1000000;

void *__xcc_pages(size_t n);
void __xcc_unpages(void *p, size_t n);

void *
__xcc_pages(size_t n)
{
	void *p = (void *)g_next;

	g_next += n;
	return p;
}

void
__xcc_unpages(void *p, size_t n)
{
	(void)p;
	(void)n;
}

static uint64_t
hash(const void *p, size_t n, uint64_t h)
{
	const unsigned char *b = p;

	while (n--)
		h = (h ^ *b++) * 1099511628211ull;
	return h;
}

#define N 100

static unsigned char *g_blocks[N];

static size_t
size_of(int i)
{
	return (size_t)((i * 37) % 200 + 1);
}

/* fill block i with its own bytes */
static void
fill(int i)
{
	size_t k;

	for (k = 0; k < size_of(i); k++)
		g_blocks[i][k] = (unsigned char)(i * 7 + k);
}

/* the blocks whose bytes are not their own */
static int
spoiled(void)
{
	int i, bad = 0;
	size_t k;

	for (i = 0; i < N; i++)
		if (g_blocks[i])
			for (k = 0; k < size_of(i); k++)
				if (g_blocks[i][k] != (unsigned char)(i * 7 + k)) {
					bad++;
					break;
				}
	return bad;
}

const int ncheck = 8;

uint64_t
check(int k)
{
	int i, bad = 0;
	unsigned char *p, *q;
	size_t n;

	errno = 0;
	switch (k) {
	case 0:
		for (i = 0; i < N; i++) {
			g_blocks[i] = malloc(size_of(i));
			fill(i);
		}
		return (uint64_t)spoiled();
	case 1:
		/* aligned as C asks: 8 bytes up to 8, 16 above */
		for (i = 0; i < N; i++)
			bad += (uintptr_t)g_blocks[i] % (size_of(i) <= 8 ? 8 : 16) != 0;
		return (uint64_t)bad;
	case 2:
		for (i = 0; i < N; i += 2) {
			free(g_blocks[i]);
			g_blocks[i] = NULL;
		}
		for (i = 0; i < N; i += 4) {
			g_blocks[i] = malloc(size_of(i));
			fill(i);
		}
		return (uint64_t)spoiled();
	case 3: {
		/* grown in steps, each new byte written; the old ones kept */
		size_t had = 0, j;
		uint64_t h = 0;

		p = NULL;
		for (n = 1; n <= 3000; n = n * 3 + 1) {
			p = realloc(p, n);
			for (j = had; j < n; j++)
				p[j] = (unsigned char)(j * 13 + n);
			had = n;
			h = hash(p, n, h);
		}
		p = realloc(p, 5);
		h = hash(p, 5, h);
		free(p);
		return h;
	}
	case 4:
		for (i = 0; i < 64; i++) {
			p = malloc(64);
			memset(p, 0xFF, 64);
			free(p);
		}
		p = calloc(8, 8);
		n = 0;
		for (i = 0; i < 64; i++)
			n += p[i];
		free(p);
		return n;
	case 5:
		p = malloc(40000);
		for (n = 0; n < 40000; n += 4096)
			p[n] = (unsigned char)(n >> 12);
		q = malloc(5000);
		memset(q, 3, 5000);
		bad = 0;
		for (n = 0; n < 40000; n += 4096)
			bad += p[n] != (unsigned char)(n >> 12);
		free(p);
		free(q);
		return (uint64_t)bad + (uint64_t)spoiled() * 1000;
	case 6:
		p = malloc(0);
		q = malloc(0);
		return (uint64_t)(p != NULL && q != NULL && p != q);
	case 7: {
		/* the count and the block in volatile objects, or an optimiser
		 * answers the call itself (clang -O2 does); errno is not read:
		 * clang -O2 takes it as unchanged by calloc */
		volatile size_t huge = SIZE_MAX / 2 + 2;
		void *volatile big = calloc(huge, 2);

		return (uint64_t)(big == NULL);
	}
	}
	return 0;
}
