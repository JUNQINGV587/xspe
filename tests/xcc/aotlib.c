/* SPDX-License-Identifier: GPL-3.0-or-later */
/* The bitcode side of xcc_aotlib (aotlib.cmake): an image without an entry, which the host enters through
 * the thunks of its functions, as a kit's C is: the resolute's main calls kit_main. It calls host functions
 * of each class, one that calls its functions back from within, reads and writes a host object, keeps a
 * thread-local count, and has a second host thread run on a state of its own; host threads at once count
 * on its atomics, which must lose no step. */
extern int host_counter;
int host_twice(int x);
double host_scale(double x, float f);
int host_call_back(int x);
void host_say(const char *s, long v);
void host_threads(void);
void host_race(void);
long aot_added(void);
long aot_swapped(void);
unsigned aot_bits(void);

static __thread int tls_count = 5;

/* nothing reaches it: not lowered, so the host thread-local it names need not exist */
static int
unreached(void)
{
	extern __thread int host_tls;

	return host_tls;
}

int aot_square(int x) { return x * x; }
double aot_mix(double a, float b, int c) { return a * b + c; }
unsigned char aot_byte(unsigned v) { return (unsigned char)(v + 1); }
int aot_tls_bump(void) { return ++tls_count; }

static long added, swapped;
static unsigned bits;

/* N steps of each atomic, from host threads at once: fetch_add, a compare-and-swap loop, fetch_or */
void
aot_count(int n, int bit)
{
	int i;

	for (i = 0; i < n; i++) {
		long old = __atomic_load_n(&swapped, __ATOMIC_ACQUIRE);

		__atomic_fetch_add(&added, 1, __ATOMIC_SEQ_CST);
		while (!__atomic_compare_exchange_n(&swapped, &old, old + 1, 0, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST))
			;
	}
	__atomic_fetch_or(&bits, 1u << bit, __ATOMIC_SEQ_CST);
}

long aot_added(void) { return added; }
long aot_swapped(void) { return swapped; }
unsigned aot_bits(void) { return bits; }

void
kit_main(void)
{
	host_say("twice", host_twice(21));
	host_say("scale x1000", (long)(host_scale(1.5, 2.0f) * 1000));
	host_say("callback", host_call_back(7));
	host_counter += 3;
	host_say("counter", host_counter);
	host_say("tls", aot_tls_bump());
	host_threads();
	host_say("tls again", aot_tls_bump());
	host_race();
	host_say("added", aot_added());
	host_say("swapped", aot_swapped());
	host_say("bits", (long)aot_bits());
}
