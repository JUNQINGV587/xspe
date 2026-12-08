/* SPDX-License-Identifier: GPL-3.0-or-later */
/* the C side of elfout.cmake: links the object tests/rec/elfout.lisp wrote
 * (src/rec/elfout.lisp) and calls what it defines */
#include <stdint.h>
#include <stdio.h>

int aot_answer(void);
int aot_call(void);
uint64_t *aot_ptr(void);
extern uint64_t aot_value;
extern unsigned char aot_zero[64];

int
host_add(int a, int b)
{
	return a + b;
}

int
main(void)
{
	int i, z = 0;

	for (i = 0; i < 64; i++)
		z |= aot_zero[i];
	printf("aot_answer %d\naot_call %d\naot_ptr is &aot_value: %d\naot_value %llx\naot_zero %d\n", aot_answer(),
	    aot_call(), aot_ptr() == &aot_value, (unsigned long long)*aot_ptr(), z);
	return 0;
}
