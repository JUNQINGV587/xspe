/* SPDX-License-Identifier: GPL-3.0-or-later */
/* initialisers with braces left out (C23 6.7.11), static and automatic: = {0}
 * for a struct whose first member is an array, as ctil's C writes for its
 * state; a struct's arrays and inner structs given flat; a designator, then
 * elements that follow it; a union's first member. check(k) is one answer
 * each (tests/xcc/runfile.lisp, driver.c). */
#include <stdint.h>

struct inner {
	uint8_t b[3];
	uint16_t h;
};

struct state {
	uint64_t reg[4];
	struct inner in[2];
	uint32_t last;
};

union word {
	uint32_t w;
	uint8_t b[4];
};

static struct state zero = {0};
static struct state flat = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13};
static struct state mixed = {{1}, 2, 3, 4, 5, {6, 7}, .last = 9};
static struct state after = {.in[1].b = {7}, 8, 9};
static union word u = {0x11223344};
static uint16_t grid[2][3] = {1, 2, 3, 4};

static uint64_t
sum(const struct state *s)
{
	uint64_t r = s->last;
	int i, j;

	for (i = 0; i < 4; i++)
		r = r * 31 + s->reg[i];
	for (i = 0; i < 2; i++) {
		for (j = 0; j < 3; j++)
			r = r * 31 + s->in[i].b[j];
		r = r * 31 + s->in[i].h;
	}
	return r;
}

uint64_t
check(int k)
{
	struct state local = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13};
	struct state lzero = {0};
	uint16_t lgrid[2][3] = {1, 2, 3, 4};

	switch (k) {
	case 0:
		return sum(&zero);
	case 1:
		return sum(&flat);
	case 2:
		return sum(&mixed);
	case 3:
		return sum(&after);
	case 4:
		return u.w;
	case 5:
		return (uint64_t)grid[0][2] << 32 | (uint64_t)grid[1][0] << 16 | grid[1][2];
	case 6:
		return sum(&local) ^ sum(&lzero);
	case 7:
		return (uint64_t)lgrid[0][2] << 32 | (uint64_t)lgrid[1][0] << 16 | lgrid[1][2];
	}
	return 0;
}

const int ncheck = 8;
