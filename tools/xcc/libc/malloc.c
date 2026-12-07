/* SPDX-License-Identifier: GPL-3.0-or-later */
/*
 * malloc.c: <stdlib.h>'s memory management ([C23] 7.24.3), xcc's C library.
 *
 * Size classes, no header on a small block. Memory comes in slabs of 64 KiB,
 * aligned to their size, from the program's page source (__xcc_pages, the
 * sys layer's map call); a slab holds blocks of one class, and its first 16
 * bytes say which, so free() finds a block's class from its address alone.
 * Each class keeps a list of its free blocks, linked through their first 8
 * bytes, and a slab it carves new blocks from. A request above the largest
 * class has slabs of its own, its size in their header.
 *
 * Why so: ctil asks for some 200,000 small blocks a run, frees a quarter
 * (tools/xcc/libc/README.md has the counts); a header of 16 bytes on a block
 * of 8, as other allocators keep, doubles what it uses. A block is aligned
 * as C asks for its size: 8 bytes up to 8, 16 above.
 *
 * One thread: the programs xcc builds so far run one (ctil's workers are
 * processes).
 */
#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define SLAB 65536u		/* a slab's size and alignment */
#define HEAD 16u		/* its header */
#define BIG 0xFFFFFFFFu		/* the class of a slab of one large block */

/* the program's page source: n bytes (a multiple of SLAB) of zeros aligned
 * to SLAB, or NULL; and their return */
void *__xcc_pages(size_t n);
void __xcc_unpages(void *p, size_t n);

static const uint32_t class_size[] = {
	8, 16, 32, 48, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512,
	640, 768, 896, 1024, 1280, 1536, 1792, 2048
};
#define NCLASS (sizeof class_size / sizeof class_size[0])

struct slab {
	uint32_t cls;		/* the class, or BIG */
	uint32_t pad;
	size_t size;		/* BIG: the bytes asked; else unused */
};

static struct {
	void *free[NCLASS];	/* each class's free blocks */
	char *next[NCLASS];	/* where the next new block is carved */
	char *end[NCLASS];	/* the end of that slab */
} g_malloc;

static uint32_t
class_of(size_t n)
{
	uint32_t c = 0;

	while (class_size[c] < n)
		c++;
	return c;
}

static struct slab *
slab_of(void *p)
{
	return (struct slab *)((uintptr_t)p & ~(uintptr_t)(SLAB - 1));
}

void *
malloc(size_t n)
{
	uint32_t c;
	void *p;

	if (n > class_size[NCLASS - 1]) {
		size_t whole = (n + HEAD + SLAB - 1) / SLAB * SLAB;
		struct slab *s;

		if (n > SIZE_MAX - HEAD - SLAB || (s = __xcc_pages(whole)) == NULL) {
			errno = ENOMEM;
			return NULL;
		}
		s->cls = BIG;
		s->size = n;
		return (char *)s + HEAD;
	}
	c = class_of(n == 0 ? 1 : n);
	if (g_malloc.free[c]) {
		p = g_malloc.free[c];
		g_malloc.free[c] = *(void **)p;
		return p;
	}
	if (g_malloc.next[c] == NULL || g_malloc.next[c] + class_size[c] > g_malloc.end[c]) {
		struct slab *s = __xcc_pages(SLAB);

		if (s == NULL) {
			errno = ENOMEM;
			return NULL;
		}
		s->cls = c;
		/* the first block after the header, at the class's alignment */
		g_malloc.next[c] = (char *)s + HEAD;
		g_malloc.end[c] = (char *)s + SLAB;
	}
	p = g_malloc.next[c];
	g_malloc.next[c] += class_size[c];
	return p;
}

void
free(void *p)
{
	struct slab *s;

	if (p == NULL)
		return;
	s = slab_of(p);
	if (s->cls == BIG) {
		__xcc_unpages(s, (s->size + HEAD + SLAB - 1) / SLAB * SLAB);
		return;
	}
	*(void **)p = g_malloc.free[s->cls];
	g_malloc.free[s->cls] = p;
}

void *
calloc(size_t n, size_t m)
{
	void *p;

	if (m && n > SIZE_MAX / m) {
		errno = ENOMEM;
		return NULL;
	}
	p = malloc(n * m);
	if (p)
		memset(p, 0, n * m);
	return p;
}

/* the block itself while the new size fits its class (or its slabs) */
void *
realloc(void *p, size_t n)
{
	struct slab *s;
	size_t have;
	void *q;

	if (p == NULL)
		return malloc(n);
	if (n == 0) {
		/* C23 leaves it undefined; as glibc: freed, and no block */
		free(p);
		return NULL;
	}
	s = slab_of(p);
	if (s->cls == BIG) {
		have = s->size;
		if (n <= (have + HEAD + SLAB - 1) / SLAB * SLAB - HEAD && n > class_size[NCLASS - 1]) {
			s->size = n;
			return p;
		}
	} else {
		have = class_size[s->cls];
		if (n <= have && (s->cls == 0 || n > class_size[s->cls - 1]))
			return p;
	}
	q = malloc(n);
	if (q == NULL)
		return NULL;
	memcpy(q, p, have < n ? have : n);
	free(p);
	return q;
}
