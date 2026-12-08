/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc's structs and unions as values: passed, returned, assigned and
 * initialised whole, compound literals and designated initialisers. check(k)
 * is one answer each; tests/xcc/runfile.lisp prints them from the C bitcode's
 * interpreter, tests/xcc/driver.c from the same file built by the C compiler
 * of the build, against one golden file. */
#include <stdint.h>

struct pair {
	int32_t x, y;
};

/* a 512-bit integer, as ctil's iv: eight words passed and returned whole */
struct wide {
	uint64_t w[8];
};

/* above 128 bytes, with a tail that is not a multiple of 8 */
struct blob {
	uint8_t b[203];
};

union bits {
	uint64_t u;
	uint32_t half[2];
	uint8_t byte[8];
};

struct nest {
	struct pair p;
	int16_t k[3];
	struct pair q;
};

/* each member initialised with its own type, not the first one's */
struct mixed {
	char c;
	int32_t x;
	uint16_t h;
	int64_t big;
};

static struct pair
mk(int32_t x, int32_t y)
{
	struct pair p;

	p.x = x;
	p.y = y;
	return p;
}

static struct pair
swap(struct pair p)
{
	int32_t t = p.x;

	p.x = p.y;
	p.y = t;
	return p;
}

/* the callee writes its copy only */
static int32_t
spoil(struct pair p)
{
	p.x = 999;
	return p.x + p.y;
}

static struct wide
wadd(struct wide a, struct wide b)
{
	struct wide r;
	uint64_t carry = 0;
	int i;

	for (i = 0; i < 8; i++) {
		uint64_t s = a.w[i] + b.w[i];
		uint64_t c1 = s < a.w[i];
		uint64_t t = s + carry;

		carry = c1 | (t < s);
		r.w[i] = t;
	}
	return r;
}

static struct wide
wfrom(uint64_t v)
{
	struct wide r = {{v}};

	return r;
}

static struct blob
bfill(uint8_t seed)
{
	struct blob b;
	int i;

	for (i = 0; i < 203; i++)
		b.b[i] = (uint8_t)(seed + i * 7);
	return b;
}

static uint32_t
bsum(struct blob b)
{
	uint32_t s = 0;
	int i;

	for (i = 0; i < 203; i++)
		s = s * 31 + b.b[i];
	return s;
}

static union bits
flip(union bits v)
{
	uint32_t t = v.half[0];

	v.half[0] = v.half[1];
	v.half[1] = t;
	return v;
}

static int32_t
sum3(const int32_t *a)
{
	return a[0] + a[1] + a[2];
}

static struct mixed gmixed = {1, 300, 60000, -5};
static struct nest gnest = {.q = {7, 8}, .k = {[2] = 9}, .p.y = -3};
static int32_t sparse[] = {[4] = 40, 1, [1] = 10};
static union bits gbits = {.half = {0x11111111, 0x22222222}};

const int ncheck = 26;

uint64_t
check(int k)
{
	struct pair a = mk(3, 4), b;
	struct wide w;
	struct blob bl;
	union bits u;
	struct mixed m = {2, 400, 65535, -6};
	struct nest n = {{1, 2}, {3, 4, 5}, {6, 7}};

	switch (k) {
	case 0: return (uint64_t)(a.x * 100 + a.y);
	case 1: b = swap(a); return (uint64_t)(b.x * 100 + b.y);
	case 2: return (uint64_t)(spoil(a) * 1000 + a.x);
	case 3: return (uint64_t)swap(swap(mk(5, 6))).y;
	case 4: return (uint64_t)mk(7, 8).y;
	case 5: b = a; a.x = 11; return (uint64_t)(b.x * 100 + a.x);
	case 6: return (uint64_t)(k > 3 ? mk(1, 2) : mk(3, 4)).x;
	case 7: k = (b = mk(9, 10)).y; return (uint64_t)(k * 100 + b.x);
	case 8:
		w = wadd(wfrom(0xFFFFFFFFFFFFFFFF), wfrom(1));
		return w.w[0] + w.w[1] * 16 + w.w[2] * 256;
	case 9:
		w = wfrom(0xFFFFFFFFFFFFFFFF);
		w.w[1] = 0xFFFFFFFFFFFFFFFF;
		w = wadd(w, w);
		return w.w[0] ^ w.w[1] ^ (w.w[2] << 32);
	case 10: return bsum(bfill(3));
	case 11: bl = bfill(5); bl.b[202] = 1; return bsum(bl) + bl.b[201];
	case 12: u.u = 0x0123456789ABCDEF; return flip(u).u;
	case 13: return flip(gbits).byte[1];
	case 14: return (uint64_t)(m.c + m.x + m.h + m.big);
	case 15: return (uint64_t)(gmixed.c + gmixed.x + gmixed.h + gmixed.big);
	case 16: return (uint64_t)(gnest.p.x * 10000 + gnest.p.y * 1000 + gnest.k[2] * 100 + gnest.q.x * 10 + gnest.q.y);
	case 17: return (uint64_t)(n.p.y * 1000 + n.k[1] * 100 + n.q.x * 10 + n.q.y);
	case 18: return sizeof sparse / sizeof sparse[0] * 1000 + (uint64_t)(sparse[1] + sparse[4] + sparse[5]);
	case 19: return (uint64_t)(struct pair){.y = 12}.y;
	case 20: return (uint64_t)((struct pair){.x = 5}.y + (int32_t){41});
	case 21: return (uint64_t)sum3((int32_t[]){4, 5, 6});
	case 22: n.q = mk(-1, -2); return (uint64_t)(n.q.x * 10 + n.q.y);
	case 23: n.p = n.q; return (uint64_t)(n.p.x + n.p.y * 10);
	case 24: { struct nest copy = n; n.k[0] = 0; return (uint64_t)(copy.k[0] + n.k[0]); }
	case 25: { union bits v = {.byte = {[7] = 0x80}}; return v.u; }
	}
	return 0;
}
