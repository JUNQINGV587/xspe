/* SPDX-License-Identifier: GPL-3.0-or-later */
/* __attribute__((constructor)): xcc's table __xcc_ctors, the constructors in
 * the order a program's start calls them (a lower priority first, those
 * without one last, in the order of their definitions), then 0. Run by xcc
 * only (a native build has no table): as a program on the kit, the start
 * (libc/start.c) has called them before main; run lowered, check(0) calls
 * them as the start would. check(k) is one answer each (tests/xcc/runfile.lisp,
 * driver.c). The empty asm, which kit.c's initialiser opens with, is no
 * instruction. */
#include <stdint.h>

extern void (*const __xcc_ctors[])(void);

static uint64_t order;
static int ran;
[[gnu::unused]] static int spare;
[[maybe_unused, gnu::cold]] static void unused_fn(void) {}

static void
note(unsigned v)
{
	order = order << 4 | v;
	ran++;
}

__attribute__((constructor)) static void
late(void)
{
	__asm__ __volatile__("");
	note(3);
}

__attribute__((constructor(200), unused)) static void
second(void)
{
	note(2);
}

static void after(void) __attribute__((constructor));

__attribute__((constructor(101))) static void
first(void)
{
	note(1);
}

static void
after(void)
{
	note(4);
}

const int ncheck = 2;

uint64_t
check(int k)
{
	void (*const *p)(void);
	uint64_t n = 0;

	switch (k) {
	case 0:
		if (ran == 0)
			for (p = __xcc_ctors; *p; p++)
				(*p)();
		return order;
	case 1:
		for (p = __xcc_ctors; *p; p++)
			n++;
		return n << 8 | (uint64_t)ran;
	}
	return 0;
}
