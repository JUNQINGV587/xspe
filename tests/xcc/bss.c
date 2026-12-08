/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Objects with static storage that nothing initialises: their place is in the
 * zeroed bytes after xcc's image (tools/xcc/README.md), so the image keeps
 * their size and not their zeros (xcc_bss_size checks the file). Each starts
 * as zeros, keeps what is written, and an address constant in the data finds
 * one (the second pass's address of the zeroed bytes). check(k) is one answer
 * each (tests/xcc/runfile.lisp, driver.c). */
#include <stdint.h>

static unsigned char big[1 << 20];
int counter;
static int64_t table[1000];
int *const where = &counter;		/* initialised data that holds a zeroed object's address */
static char tail = 7;			/* initialised: in the data, not the zeroed bytes */

const int ncheck = 5;

uint64_t
check(int k)
{
	uint64_t sum = 0;
	int i;

	switch (k) {
	case 0:				/* zeros at the start */
		for (i = 0; i < (int)sizeof big; i += 4096)
			sum += big[i];
		for (i = 0; i < 1000; i++)
			sum += (uint64_t)table[i];
		return sum + (uint64_t)counter;
	case 1:				/* what is written stays */
		for (i = 0; i < (int)sizeof big; i += 4096)
			big[i] = (unsigned char)(i >> 12);
		for (i = 0; i < (int)sizeof big; i += 4096)
			sum += big[i];
		return sum;
	case 2:
		for (i = 0; i < 1000; i++)
			table[i] = (int64_t)i * i;
		return (uint64_t)table[999] + (uint64_t)table[1];
	case 3:				/* through the address in the data */
		*where = 41;
		return (uint64_t)(counter + 1);
	case 4:
		return (uint64_t)tail + (uint64_t)(big[sizeof big - 1] == 0);
	}
	return 0;
}
