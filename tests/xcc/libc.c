/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xcc's C library (tools/xcc/libc): <string.h>, <ctype.h>, and <stdlib.h>'s
 * conversions and sort. Lowered with the library's files and run by the C
 * bitcode's interpreter (tests/xcc/runfile.lisp), and built by the C compiler of
 * the build with the host's C library (driver.c): the same answers. */
#define _POSIX_C_SOURCE 200809L	/* the host's strnlen and strtok_r */
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* a hash of n bytes, so a whole buffer is one answer */
static uint64_t
hash(const void *p, size_t n)
{
	const unsigned char *b = p;
	uint64_t h = 1469598103934665603ull;

	while (n--)
		h = (h ^ *b++) * 1099511628211ull;
	return h;
}

static int
sign(int v)
{
	return v < 0 ? -1 : v > 0;
}

struct rec {
	int key;
	int order;
};

static int
by_key(const void *a, const void *b)
{
	const struct rec *x = a, *y = b;

	return x->key - y->key;
}

static int
by_int(const void *a, const void *b)
{
	int x = *(const int *)a, y = *(const int *)b;

	return x < y ? -1 : x > y;
}

/* a strtol-family answer: the value, where it stopped, and errno */
static uint64_t
conv(long long v, const char *s, const char *end, int err)
{
	return (uint64_t)v * 31 + (uint64_t)(end - s) * 7 + (uint64_t)err;
}

const int ncheck = 24;

uint64_t
check(int k)
{
	char buf[64], other[64];
	char *end;
	long long v;
	int i, err;
	struct rec recs[300];
	int nums[100];

	memset(buf, 0, sizeof buf);
	errno = 0;
	switch (k) {
	case 0: return strlen("") + strlen("hello") * 10 + strnlen("abcdef", 3) * 100;
	case 1:
		return (uint64_t)(sign(strcmp("abc", "abd")) + 3) + (uint64_t)(sign(strcmp("abc", "ab")) + 3) * 10 +
		    (uint64_t)(sign(strcmp("\xff", "a")) + 3) * 100 + (uint64_t)(sign(strncmp("abcX", "abcY", 3)) + 3) * 1000 +
		    (uint64_t)(sign(memcmp("ab\0c", "ab\0d", 4)) + 3) * 10000;
	case 2: strcpy(buf, "one"); strcat(buf, ", two"); strncat(buf, "threeXX", 5); return hash(buf, sizeof buf);
	case 3: strncpy(buf, "ab", 6); buf[7] = 'z'; strncpy(buf + 8, "abcdefgh", 3); return hash(buf, sizeof buf);
	case 4: { const char *s = "hello"; return (uint64_t)(strchr(s, 'l') - s) + (uint64_t)strchr(s, 'l')[1] * 10 +
		    (uint64_t)(strchr(s, 0) - s) * 10000 + (uint64_t)(strchr(s, 'z') == NULL) * 100000; }
	case 5: { const char *s = "a/b/c", *h = "haystack"; return (uint64_t)(strrchr(s, '/') - s) + (uint64_t)(strstr(h, "st") - h) * 100 +
		    (uint64_t)(strstr(h, "") == h) * 10000 + (uint64_t)(strstr("abc", "abcd") == NULL) * 100000; }
	case 6: return strspn("  \tx y", " \t") + strcspn("abc;def", ";,") * 10 + (uint64_t)(*strpbrk("hello, world", ", ")) * 100;
	case 7:
		strcpy(buf, "  one,two;;three  ");
		end = buf;
		v = 0;
		{
			char *t, *save;

			for (t = strtok_r(buf, " ,;", &save); t; t = strtok_r(NULL, " ,;", &save))
				v = v * 1000 + (long long)strlen(t) * 10 + t[0];
		}
		return (uint64_t)v;
	case 8: strcpy(buf, "a b"); strtok(buf, " "); return (uint64_t)strtok(NULL, " ")[0] + (uint64_t)(strtok(NULL, " ") == NULL) * 1000;
	case 9:
		for (i = 0; i < 64; i++)
			buf[i] = (char)i;
		memmove(buf + 4, buf, 20);
		memmove(other, buf, 64);
		memmove(other + 1, other + 9, 30);
		memset(other + 50, 0xAB, 5);
		return hash(buf, 64) ^ hash(other, 64);
	case 10: { const char *s = "abcdef"; return (uint64_t)((const char *)memchr(s, 'd', 6) - s) * 10 + (uint64_t)(memchr(s, 'd', 3) == NULL); }
	case 11:
		v = 0;
		for (i = -1; i < 256; i++)
			v = v * 3 + !!isdigit(i) + !!isalpha(i) * 2 + !!isspace(i) * 4 + !!isupper(i) * 8 + !!islower(i) * 16 +
			    !!isxdigit(i) * 32 + !!isprint(i) * 64 + !!ispunct(i) * 128 + !!iscntrl(i) * 256 + !!isgraph(i) * 512 +
			    !!isalnum(i) * 1024 + !!isblank(i) * 2048 + toupper(i) * 3 + tolower(i) * 5;
		return (uint64_t)v;
	case 12: { const char *s = "  -1234xyz"; v = strtol(s, &end, 10); return conv(v, s, end, errno); }
	case 13: { const char *s = "0x7fffffffffffffff9"; v = strtoll(s, &end, 0); err = errno; return conv(v, s, end, err); }
	case 14: { const char *s = "-9223372036854775808"; v = strtoll(s, &end, 10); return conv(v, s, end, errno); }
	case 15: { const char *s = "-9223372036854775809"; v = strtoll(s, &end, 10); return conv(v, s, end, errno); }
	case 16: { const char *s = "0777 "; v = strtol(s, &end, 0); return conv(v, s, end, errno); }
	case 17: { const char *s = "zZ"; v = strtol(s, &end, 36); return conv(v, s, end, errno); }
	case 18: { const char *s = "0x"; v = strtol(s, &end, 16); return conv(v, s, end, errno); }
	case 19: {
		const char *s = "-1";
		uint64_t a, b;

		v = (long long)strtoul(s, &end, 10);
		a = conv(v, s, end, errno);
		b = strtoull("18446744073709551616", NULL, 10);
		return a ^ b ^ (uint64_t)errno;
	}
	case 20: {
		const char *s = "  +";
		uint64_t a;

		v = strtol(s, &end, 10);
		a = conv(v, s, end, errno);
		return a + (uint64_t)atoi(" 42z") * 100 + (uint64_t)atol("-7") + (uint64_t)atoll("99");
	}
	case 21:
		for (i = 0; i < 300; i++) {
			recs[i].key = (i * 7919) % 13;
			recs[i].order = i;
		}
		qsort(recs, 300, sizeof recs[0], by_key);
		v = 0;
		for (i = 0; i < 300; i++)
			v = v * 31 + recs[i].key * 1000 + recs[i].order;
		return (uint64_t)v;
	case 22:
		for (i = 0; i < 100; i++)
			nums[i] = (int)((i * 2654435761u) >> 7) % 1000 - 500;
		qsort(nums, 100, sizeof nums[0], by_int);
		v = 0;
		for (i = 0; i < 100; i++)
			v = v * 31 + nums[i];
		{
			int want = nums[37];
			int *f = bsearch(&want, nums, 100, sizeof nums[0], by_int);
			int none = 2000;

			return (uint64_t)v + (uint64_t)(f && *f == want) + (uint64_t)(bsearch(&none, nums, 100, sizeof nums[0], by_int) == NULL) * 10;
		}
	case 23: return (uint64_t)abs(-5) + (uint64_t)labs(-70) * 10 + (uint64_t)llabs(LLONG_MIN + 1);
	}
	return 0;
}
