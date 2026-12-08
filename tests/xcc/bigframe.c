/* SPDX-License-Identifier: GPL-3.0-or-later */
/* frames above 32752 bytes, as the C ctil writes for a rasteriser has: each
 * place in such a frame reached with its offset in r253, an object past the
 * first 32 KiB of the frame included, and one such function calling
 * another. check(k) is one answer each (tests/xcc/runfile.lisp, driver.c). */
#include <stdint.h>

static uint64_t
fill(int n)
{
	uint8_t buf[40000];
	uint64_t tail = 5, *p = &tail;
	uint64_t sum = 0;
	int i;

	for (i = 0; i < 40000; i++)
		buf[i] = (uint8_t)(i * 7 + n);
	for (i = 0; i < 40000; i += 3)
		sum += buf[i];
	*p += sum;
	return tail ^ (uint64_t)buf[39999] << 32;
}

static uint64_t
deeper(int n)
{
	uint32_t a[20000];
	uint64_t r;
	int i;

	for (i = 0; i < 20000; i++)
		a[i] = (uint32_t)(i * n + 1);
	r = n ? deeper(n - 1) : 0;
	return r * 31 + a[n * 997] + a[19999];
}

uint64_t
check(int k)
{
	switch (k) {
	case 0:
		return fill(1);
	case 1:
		return fill(200);
	case 2:
		return deeper(3);
	}
	return 0;
}

const int ncheck = 3;
