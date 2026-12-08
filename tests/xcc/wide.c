/* SPDX-License-Identifier: GPL-3.0-or-later */
/* a struct of more than 256 members, as the state ctil's C keeps for a
 * kit's machine has: its size, members at both ends, and the last one's
 * place. check(k) is one answer each (tests/xcc/runfile.lisp, driver.c). */
#include <stddef.h>
#include <stdint.h>

#define M1(p) uint32_t p;
#define M10(p) M1(p##0) M1(p##1) M1(p##2) M1(p##3) M1(p##4) M1(p##5) M1(p##6) M1(p##7) M1(p##8) M1(p##9)
#define M100(p) M10(p##0) M10(p##1) M10(p##2) M10(p##3) M10(p##4) M10(p##5) M10(p##6) M10(p##7) M10(p##8) M10(p##9)

struct wide {
	M100(a)
	M100(b)
	M100(c)
	uint8_t last;
};

static struct wide w;

uint64_t
check(int k)
{
	switch (k) {
	case 0:
		return sizeof(struct wide);
	case 1:
		w.a00 = 3;
		w.b57 = 5;
		w.c99 = 7;
		w.last = 2;
		return (uint64_t)w.c99 << 24 | (uint64_t)w.b57 << 16 | (uint64_t)w.a00 << 8 | w.last;
	case 2:
		return offsetof(struct wide, last) << 16 | offsetof(struct wide, b57);
	}
	return 0;
}

const int ncheck = 3;
