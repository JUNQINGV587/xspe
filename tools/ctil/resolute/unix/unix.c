/* unix.c - the unix resolute's out-of-line host functions and start-up.
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
#define _DEFAULT_SOURCE /* glibc: mmap flags and clock_gettime under -std=c99 */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <time.h>

#include "ps3rt.h"
#include "unix.h"

uint8_t *lps3_mem;

void lps3_trap(const char *what, const char *where)
{
	fflush(stdout);
	fprintf(stderr, "lisp-ps3: trap: %s at %s\n", what, where);
	abort();
}

void ctil_host_write_string(const char *s) { fputs(s, stdout); }
void ctil_host_write_dec(int64_t x) { printf("%" PRId64, x); }
void ctil_host_write_udec(uint64_t x) { printf("%" PRIu64, x); }
void ctil_host_write_hex(uint64_t x, uint8_t digits) { printf("%0*" PRIX64, (int)digits, x); }
void ctil_host_newline(void) { putchar('\n'); }

uint64_t ctil_host_timebase(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	/* 79 800 000 ticks per second */
	return (uint64_t)ts.tv_sec * 79800000u + (uint64_t)ts.tv_nsec * 798u / 10000u;
}

/* the entry the description defines with (define-entry ... "lps3_main" ...) */
void lps3_main(void);

int main(void)
{
	void *m = mmap(NULL, (size_t)1 << 32, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (m == MAP_FAILED) {
		perror("lisp-ps3: mmap of guest memory");
		return 1;
	}
	lps3_mem = m;
	lps3_main();
	fflush(stdout);
	return 0;
}
