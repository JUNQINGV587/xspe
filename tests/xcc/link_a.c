/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's programs of several files: a name with external linkage stands
 * for its one definition in another file, a static one is each file's own.
 * check(k) is one answer each (tests/xcc/runfile.lisp, driver.c). */
#include "link.h"

/* the same name as link_b.c's, which keeps its own */
static int32_t
helper(void)
{
	return 1;
}

static int32_t count_a;

int32_t
a_twice(int32_t v)
{
	return v * 2;
}

/* an object this file defines, which link_b.c's table points to */
int32_t a_cell = 31;

const int ncheck = 7;

uint64_t
check(int k)
{
	switch (k) {
	case 0: return (uint64_t)(helper() * 10 + b_helper());
	case 1: return (uint64_t)counter;
	case 2: bump(5); return (uint64_t)(bump(1) * 100 + counter);
	case 3: return (uint64_t)(primes[0] + primes[4]);
	case 4: return (uint64_t)(hooks[0](21) + hooks[1](4));
	case 5: count_a = 3; return (uint64_t)(count_a * 10 + b_helper());
	case 6: { extern int32_t *const cell_of_a; return (uint64_t)*cell_of_a; }
	}
	return 0;
}
