/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's static objects that hold addresses (of strings, objects,
 * members, elements and functions), and goto. check(k) is one answer each
 * (tests/xcc/runfile.lisp, driver.c). */
#include <stdint.h>

struct entry {
	const char *name;
	int32_t (*fn)(int32_t);
	const int32_t *arg;
};

static int32_t
twice(int32_t v)
{
	return v * 2;
}

static int32_t
square(int32_t v)
{
	return v * v;
}

static const int32_t args[4] = {3, 5, 7, 11};
static int32_t grid[3][4];
static struct {
	int32_t pad;
	int32_t cell[5];
} box = {1, {10, 20, 30, 40, 50}};

static const char *const names[] = {"zero", "one", "two", "three"};
static const struct entry table[] = {
	{"twice", twice, &args[1]},
	{"square", square, args + 3},
	{"none", 0, 0},
};
static int32_t *const into_box = &box.cell[2];
static int32_t *const past = box.cell + 4;
static int32_t (*const ops[])(int32_t) = {twice, square, &twice};
static int32_t *const row = grid[2];
static const char *const tail = "abcdef" + 2;

static int32_t
length(const char *s)
{
	int32_t n = 0;

	while (s[n])
		n++;
	return n;
}

/* a loop made of goto, objects in registers across it */
static int64_t
gsum(int32_t n)
{
	int64_t s = 0;
	int32_t i = 0, last = 0;

again:
	if (i >= n)
		goto done;
	last = i * i;
	s += last;
	i++;
	goto again;
done:
	return s * 1000 + last;
}

/* out of two loops at once */
static int32_t
find(int32_t want)
{
	int32_t i, j;

	for (i = 0; i < 3; i++)
		for (j = 0; j < 4; j++)
			if (grid[i][j] == want)
				goto found;
	return -1;
found:
	return i * 10 + j;
}

const int ncheck = 14;

uint64_t
check(int k)
{
	static const char *const local[] = {"x", "yy", "zzz"};
	static int32_t *const cell3 = &box.cell[3];

	grid[1][2] = 66;
	grid[2][3] = 77;
	switch (k) {
	case 0: return (uint64_t)(length(names[3]) * 10 + length(names[0]));
	case 1: return (uint64_t)names[2][1];
	case 2: return (uint64_t)table[0].fn(*table[0].arg);
	case 3: return (uint64_t)table[1].fn(*table[1].arg);
	case 4: return (uint64_t)(table[2].fn == 0 && table[2].arg == 0) * 10 + (uint64_t)length(table[1].name);
	case 5: return (uint64_t)(*into_box + *past);
	case 6: return (uint64_t)(ops[0](4) + ops[1](4) + ops[2](1));
	case 7: return (uint64_t)row[3];
	case 8: return (uint64_t)(length(tail) * 100 + tail[0]);
	case 9: return (uint64_t)(length(local[2]) * 10 + *cell3);
	case 10: return (uint64_t)gsum(5);
	case 11: return (uint64_t)gsum(0);
	case 12: return (uint64_t)(find(66) * 100 + find(77));
	case 13: return (uint64_t)find(5);
	}
	return 0;
}
