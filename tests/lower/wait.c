/* wait.c - tests/lower/wait.lisp: a clock that says when it is read, and work that moves it 1000 us on */
/* SPDX-License-Identifier: GPL-3.0-or-later */
#include <stdio.h>

#include "unix.h"

static unsigned long long wt_now;

unsigned long long CTIL_N(host_wt_clock)(void)
{
	printf("  clock read: %llu\n", wt_now);
	return wt_now;
}

void CTIL_N(host_wt_work)(void)
{
	wt_now += 1000;
	printf("  work: the clock is %llu\n", wt_now);
}

void CTIL_N(host_wt_other)(void) { printf("  a host call no LOCK-FREE-HOSTS lists\n"); }
