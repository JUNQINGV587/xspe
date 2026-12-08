/* SPDX-License-Identifier: GPL-3.0-or-later */
/* The host side of xcc_aotlib (aotlib.cmake): the functions and the object aotlib.c's image calls and reads,
 * built by the system's C compiler; it calls the image's functions back through their thunks, from within a
 * call of its own and from a second thread. */
#include <pthread.h>
#include <stdio.h>

int host_counter = 10;

int aot_square(int x);
double aot_mix(double a, float b, int c);
unsigned char aot_byte(unsigned v);
int aot_tls_bump(void);
void aot_count(int n, int bit);

int host_twice(int x) { return 2 * x; }
double host_scale(double x, float f) { return x * f + aot_mix(0.5, 2.0f, 1); }
int host_call_back(int x) { return aot_square(x) + aot_byte(255); }
void host_say(const char *s, long v) { printf("%s %ld\n", s, v); }

static void *
thread_main(void *p)
{
	int a = aot_tls_bump(), b = aot_tls_bump();

	(void)p;
	printf("thread tls %d %d\n", a, b);
	return NULL;
}

/* four threads at once on the image's atomics */
static void *
racer(void *p)
{
	aot_count(100000, (int)(long)p);
	return NULL;
}

void
host_race(void)
{
	pthread_t t[4];
	long i;

	for (i = 0; i < 4; i++)
		pthread_create(&t[i], NULL, racer, (void *)i);
	for (i = 0; i < 4; i++)
		pthread_join(t[i], NULL);
}

void
host_threads(void)
{
	pthread_t t;

	pthread_create(&t, NULL, thread_main, NULL);
	pthread_join(t, NULL);
}
