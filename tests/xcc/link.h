/* SPDX-License-Identifier: GPL-3.0-or-later */
/* what link_a.c and link_b.c share: one program of two files */
#include <stdint.h>

extern int32_t counter;
extern const int32_t primes[];
int32_t hook(int32_t which, int32_t v);
int32_t *cell_of_a(void);
int32_t bump(int32_t by);
int32_t b_helper(void);
