/* swapcopy.h - guest bytes to host bytes with every SWAP bytes reversed (the presenter's uploads and write-back).
 * SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef CTIL_SWAPCOPY_H
#define CTIL_SWAPCOPY_H

#include <stdint.h>
#include <string.h>

/* BYTES of FROM into TO, every SWAP bytes reversed (0, 1: none); bytes past the last whole group are left as they
   were. Each size the formats use has its own loop: a byte loop over a size known only at run time stays scalar,
   and a fixed shuffle is vectorized by both compilers. TO and FROM never overlap (the upload and write-back
   buffers are their own mappings). */
static inline void swap_copy(uint8_t *restrict to, const uint8_t *restrict from, uint32_t bytes, uint32_t swap)
{
	uint32_t i, k;
	switch (swap) {
	case 0:
	case 1:
		memcpy(to, from, bytes);
		return;
	case 2:
		for (i = 0; i + 2 <= bytes; i += 2) {
			to[i] = from[i + 1];
			to[i + 1] = from[i];
		}
		return;
	case 4:
		for (i = 0; i + 4 <= bytes; i += 4) {
			to[i] = from[i + 3];
			to[i + 1] = from[i + 2];
			to[i + 2] = from[i + 1];
			to[i + 3] = from[i];
		}
		return;
	case 8:
		/* as a whole word: GCC leaves eight named bytes scalar, a word's byte reversal it vectorizes */
		for (i = 0; i + 8 <= bytes; i += 8) {
			uint64_t v;
			memcpy(&v, from + i, 8);
			v = v >> 56 | (v >> 40 & 0xFF00u) | (v >> 24 & 0xFF0000u) | (v >> 8 & 0xFF000000u)
				| (v << 8 & 0xFF00000000ull) | (v << 24 & 0xFF0000000000ull) | (v << 40 & 0xFF000000000000ull)
				| v << 56;
			memcpy(to + i, &v, 8);
		}
		return;
	default:
		for (i = 0; i + swap <= bytes; i += swap)
			for (k = 0; k < swap; k++)
				to[i + k] = from[i + swap - 1 - k];
	}
}

static inline uint32_t swap_u32(uint32_t v)
{
	return (v >> 24) | ((v >> 8) & 0xFF00u) | ((v << 8) & 0xFF0000u) | (v << 24);
}

static inline void swap4_words(uint8_t *restrict to, const uint8_t *restrict from, uint32_t words)
{
	uint32_t i;
	for (i = 0; i < words; i++) {
		uint32_t v;
		memcpy(&v, from + i * 4u, 4);
		v = swap_u32(v);
		memcpy(to + i * 4u, &v, 4);
	}
}

/* COUNT elements of BYTES each, FROM_STRIDE apart at FROM and TO_STRIDE apart at TO, each copied as swap_copy
   copies it: an array of interleaved vertices in one call rather than one call a vertex */
static inline void swap_copy_strided(uint8_t *restrict to, const uint8_t *restrict from, uint32_t count,
	uint32_t bytes, uint32_t from_stride, uint32_t to_stride, uint32_t swap)
{
	uint32_t k;
	if (count == 0)
		return;
	if (from_stride == bytes && to_stride == bytes &&
	    (swap <= 1u || (bytes % swap) == 0u) &&
	    (uint64_t)count * bytes <= 0xFFFFFFFFull) {
		swap_copy(to, from, count * bytes, swap);
		return;
	}
	if (swap == 4u) {
		if (bytes == 4u) {
			for (k = 0; k < count; k++, to += to_stride, from += from_stride)
				swap4_words(to, from, 1u);
			return;
		}
		if (bytes == 8u) {
			for (k = 0; k < count; k++, to += to_stride, from += from_stride)
				swap4_words(to, from, 2u);
			return;
		}
		if (bytes == 12u) {
			for (k = 0; k < count; k++, to += to_stride, from += from_stride)
				swap4_words(to, from, 3u);
			return;
		}
		if (bytes == 16u) {
			for (k = 0; k < count; k++, to += to_stride, from += from_stride)
				swap4_words(to, from, 4u);
			return;
		}
	} else if (swap <= 1u) {
		for (k = 0; k < count; k++, to += to_stride, from += from_stride)
			memcpy(to, from, bytes);
		return;
	}
	for (k = 0; k < count; k++)
		swap_copy(to + (size_t)k * to_stride, from + (size_t)k * from_stride, bytes, swap);
}

#endif
