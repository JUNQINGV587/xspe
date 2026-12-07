/* SPDX-License-Identifier: GPL-3.0-or-later */
/* the other file of tests/xcc/link_a.c's program */
#include "link.h"

int32_t a_twice(int32_t v);
extern int32_t a_cell;

static int32_t count_a = 7;

static int32_t
helper(void)
{
	return 2 + count_a;
}

static int32_t
square(int32_t v)
{
	return v * v;
}

int32_t counter = 40;
const int32_t primes[] = {2, 3, 5, 7, 11};
int32_t (*const hooks[2])(int32_t) = {a_twice, square};
int32_t *const cell_of_a = &a_cell;

int32_t
bump(int32_t by)
{
	counter += by;
	return counter;
}

int32_t
b_helper(void)
{
	return helper();
}
