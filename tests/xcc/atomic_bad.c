/* SPDX-License-Identifier: GPL-3.0-or-later */
/* what the atomics refuse, each named: an order that is not a constant, an
 * order the operation does not take, a value that is not an integer or a
 * pointer; and a thread-local object's address as a constant */
#include <stdint.h>

_Thread_local int mine;
int *const where = &mine;

uint32_t
order(uint32_t *p, int mo)
{
	return __atomic_load_n(p, mo);
}

uint32_t
released(uint32_t *p)
{
	return __atomic_load_n(p, __ATOMIC_RELEASE);
}

double
floating(double *p)
{
	return __atomic_load_n(p, __ATOMIC_RELAXED);
}
