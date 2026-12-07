/* guest.c - Metal presenter guest-memory upload helper.
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Kept separate from present.m so standalone Metal resolute tests
 * (tests/isa/mtl/resolute.cmake) can link without mem.lisp / unix.h.
 */
#include <stdint.h>
#include <stdlib.h>

#include "metal.h"
#include "swapcopy.h"
#include "unix.h"

void CTIL_N(host_mtlp_put_guest)(uint32_t offset, uint32_t ea, uint32_t bytes, uint32_t swap)
{
	uint32_t size = CTIL_N(host_mtlp_upload_size)();
	uint8_t *src;
	uint32_t i;
	if (bytes == 0 || (uint64_t)offset + bytes > size || (uint64_t)ea + bytes > 0x100000000ull)
		return;
	src = CTIL_N(mem_span)(ea, bytes);
	if (src != NULL) {
		if (swap <= 1) {
			for (i = 0; i + 4u <= bytes; i += 4u) {
				uint32_t v;
				memcpy(&v, src + i, 4);
				CTIL_N(host_mtlp_put32)(offset + i, v);
			}
			for (; i < bytes; i++)
				CTIL_N(host_mtlp_put8)(offset + i, src[i]);
			return;
		}
	}
	{
		uint8_t *tmp = (uint8_t *)malloc(bytes);
		uint8_t *sw = tmp;
		if (!tmp)
			return;
		CTIL_N(mem_copy_from)(tmp, ea, bytes);
		if (swap > 1) {
			sw = (uint8_t *)malloc(bytes);
			if (!sw) {
				free(tmp);
				return;
			}
			swap_copy(sw, tmp, bytes, swap);
			free(tmp);
		}
		for (i = 0; i + 4u <= bytes; i += 4u) {
			uint32_t v;
			memcpy(&v, sw + i, 4);
			CTIL_N(host_mtlp_put32)(offset + i, v);
		}
		for (; i < bytes; i++)
			CTIL_N(host_mtlp_put8)(offset + i, sw[i]);
		free(sw);
	}
}
