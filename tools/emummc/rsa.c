/* SPDX-License-Identifier: GPL-3.0-or-later */
/* rsa.c - numbers of up to 2048 bits as little-endian 32-bit words; multiplication modulo an odd number by
   Montgomery's method ([MONTGOMERY85]; R = 2^(32 n), the word
   by word reduction), modular exponentiation left to right, Miller-Rabin's test ([RABIN80]), an RSA key pair from them
   (tools/emummc). Not constant-time: it makes a synthetic console's key at image build time. */
#include "rsa.h"

#include "crypt.h"

#include <string.h>

#define WMAX 64 /* 2048 bits */

static void from_be(uint32_t *x, int n, const uint8_t *b, size_t len)
{
    memset(x, 0, 4 * (size_t)n);
    for (size_t i = 0; i < len; i++)
        x[i / 4] |= (uint32_t)b[len - 1 - i] << (8 * (i % 4));
}

static void to_be(uint8_t *b, size_t len, const uint32_t *x)
{
    for (size_t i = 0; i < len; i++)
        b[len - 1 - i] = (uint8_t)(x[i / 4] >> (8 * (i % 4)));
}

static int cmp(const uint32_t *a, const uint32_t *b, int n)
{
    for (int i = n - 1; i >= 0; i--)
        if (a[i] != b[i])
            return a[i] < b[i] ? -1 : 1;
    return 0;
}

/* R = A - B over N words -> the borrow */
static uint32_t sub(uint32_t *r, const uint32_t *a, const uint32_t *b, int n)
{
    uint64_t br = 0;
    for (int i = 0; i < n; i++) {
        uint64_t t = (uint64_t)a[i] - b[i] - br;
        r[i] = (uint32_t)t;
        br = (t >> 32) & 1;
    }
    return (uint32_t)br;
}

/* R (2N words) = A * B (N words each) */
static void mul(uint32_t *r, const uint32_t *a, const uint32_t *b, int n)
{
    memset(r, 0, 8 * (size_t)n);
    for (int i = 0; i < n; i++) {
        uint64_t c = 0;
        for (int j = 0; j < n; j++) {
            uint64_t t = r[i + j] + (uint64_t)a[i] * b[j] + c;
            r[i + j] = (uint32_t)t;
            c = t >> 32;
        }
        r[i + n] = (uint32_t)c;
    }
}

static uint32_t mod_small(const uint32_t *x, int n, uint32_t d)
{
    uint64_t r = 0;
    for (int i = n - 1; i >= 0; i--)
        r = ((r << 32) | x[i]) % d;
    return (uint32_t)r;
}

typedef struct {
    int n;
    uint32_t m[WMAX], r2[WMAX], one[WMAX]; /* the modulus, R^2 mod m, R mod m */
    uint32_t minv;                        /* -m^-1 mod 2^32 */
} mont;

/* R = A * B / 2^(32 n) mod m, A and B below m */
static void mmul(const mont *c, uint32_t *r, const uint32_t *a, const uint32_t *b)
{
    const int n = c->n;
    uint32_t t[WMAX + 2] = {0};
    for (int i = 0; i < n; i++) {
        uint64_t s, cy = 0;
        for (int j = 0; j < n; j++) {
            s = t[j] + (uint64_t)a[i] * b[j] + cy;
            t[j] = (uint32_t)s;
            cy = s >> 32;
        }
        s = t[n] + cy;
        t[n] = (uint32_t)s;
        t[n + 1] = (uint32_t)(s >> 32);
        const uint32_t u = t[0] * c->minv;
        s = t[0] + (uint64_t)u * c->m[0];
        cy = s >> 32;
        for (int j = 1; j < n; j++) {
            s = t[j] + (uint64_t)u * c->m[j] + cy;
            t[j - 1] = (uint32_t)s;
            cy = s >> 32;
        }
        s = t[n] + cy;
        t[n - 1] = (uint32_t)s;
        t[n] = t[n + 1] + (uint32_t)(s >> 32);
        t[n + 1] = 0;
    }
    if (t[n] || cmp(t, c->m, n) >= 0)
        sub(t, t, c->m, n);
    memcpy(r, t, 4 * (size_t)n);
}

static void mont_init(mont *c, const uint32_t *m, int n)
{
    c->n = n;
    memcpy(c->m, m, 4 * (size_t)n);
    uint32_t x = 1; /* m^-1 mod 2^32 by Newton's iteration, 5 steps from 1 bit */
    for (int i = 0; i < 5; i++)
        x *= 2 - m[0] * x;
    c->minv = (uint32_t)0 - x;
    /* R mod m, then R^2 mod m: doubling 32 n times each, less m when it passes m */
    uint32_t t[WMAX + 1] = {0};
    t[0] = 1;
    for (int k = 0; k < 2 * 32 * n; k++) {
        uint32_t top = t[n - 1] >> 31;
        for (int i = n - 1; i > 0; i--)
            t[i] = t[i] << 1 | t[i - 1] >> 31;
        t[0] <<= 1;
        if (top || cmp(t, m, n) >= 0)
            sub(t, t, m, n);
        if (k == 32 * n - 1)
            memcpy(c->one, t, 4 * (size_t)n);
    }
    memcpy(c->r2, t, 4 * (size_t)n);
}

/* R = A^E mod m in Montgomery's form (A an ordinary number below m), E of EW words */
static void mexp(const mont *c, uint32_t *r, const uint32_t *a, const uint32_t *e, int ew)
{
    uint32_t am[WMAX], x[WMAX];
    mmul(c, am, a, c->r2);
    memcpy(x, c->one, 4 * (size_t)c->n);
    for (int i = 32 * ew - 1; i >= 0; i--) {
        mmul(c, x, x, x);
        if (e[i / 32] >> (i % 32) & 1)
            mmul(c, x, x, am);
    }
    memcpy(r, x, 4 * (size_t)c->n);
}

void rsa_modexp(uint8_t *out, const uint8_t *a, const uint8_t *e, size_t en, const uint8_t *m, size_t len)
{
    const int n = (int)(len / 4), ew = (int)((en + 3) / 4);
    uint32_t aw[WMAX], mw[WMAX], ewd[WMAX], r[WMAX], one[WMAX] = {1};
    from_be(aw, n, a, len);
    from_be(mw, n, m, len);
    from_be(ewd, ew, e, en);
    mont c;
    mont_init(&c, mw, n);
    mexp(&c, r, aw, ewd, ew);
    mmul(&c, r, r, one);
    to_be(out, len, r);
}

/* SHA-256(seed || be32 counter) as a stream of bytes */
typedef struct {
    uint8_t seed[64 + 4];
    size_t n;
    uint32_t ctr;
    uint8_t blk[32];
    int left;
} drbg;

static void drbg_bytes(drbg *g, uint8_t *out, size_t n)
{
    while (n--) {
        if (!g->left) {
            g->seed[g->n] = (uint8_t)(g->ctr >> 24);
            g->seed[g->n + 1] = (uint8_t)(g->ctr >> 16);
            g->seed[g->n + 2] = (uint8_t)(g->ctr >> 8);
            g->seed[g->n + 3] = (uint8_t)g->ctr;
            g->ctr++;
            sha256(g->seed, g->n + 4, g->blk);
            g->left = 32;
        }
        *out++ = g->blk[32 - g->left--];
    }
}

/* Miller-Rabin on the odd P of N words with the bases 2, 3, 5, ... (ROUNDS of them) -> 1 when probably prime */
static int probable_prime(const uint32_t *p, int n, int rounds)
{
    static const uint32_t bases[] = {2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53,
                                     59, 61, 67, 71, 73, 79, 83, 89, 97, 101, 103, 107, 109, 113};
    mont c;
    mont_init(&c, p, n);
    uint32_t pm1[WMAX], d[WMAX], one[WMAX] = {1}, mone[WMAX];
    sub(pm1, p, one, n);
    memcpy(d, pm1, 4 * (size_t)n);
    int s = 0;
    while (!(d[0] & 1)) { /* d = (p - 1) / 2^s */
        for (int i = 0; i < n - 1; i++)
            d[i] = d[i] >> 1 | d[i + 1] << 31;
        d[n - 1] >>= 1;
        s++;
    }
    sub(mone, c.m, c.one, n); /* p - 1 in Montgomery's form */
    for (int k = 0; k < rounds; k++) {
        uint32_t b[WMAX] = {0}, y[WMAX];
        b[0] = bases[k];
        mexp(&c, y, b, d, n);
        if (!cmp(y, c.one, n) || !cmp(y, mone, n))
            continue;
        int ok = 0;
        for (int i = 1; i < s && !ok; i++) {
            mmul(&c, y, y, y);
            if (!cmp(y, mone, n))
                ok = 1;
            else if (!cmp(y, c.one, n))
                return 0;
        }
        if (!ok)
            return 0;
    }
    return 1;
}

/* a prime of 1024 bits (32 words), its two top bits set, p - 1 prime to 65537 */
static void make_prime(drbg *g, uint32_t *p)
{
    for (;;) {
        uint8_t b[128];
        drbg_bytes(g, b, sizeof b);
        b[0] |= 0xC0;
        b[127] |= 1;
        from_be(p, 32, b, sizeof b);
        if (mod_small(p, 32, 65537) == 1)
            continue;
        int small = 0;
        for (uint32_t q = 3; q < 2000 && !small; q += 2) {
            int qp = 1;
            for (uint32_t f = 3; f * f <= q && qp; f += 2)
                qp = q % f != 0;
            small = qp && mod_small(p, 32, q) == 0;
        }
        if (!small && probable_prime(p, 32, 24))
            return;
    }
}

static uint32_t powmod32(uint32_t b, uint32_t e, uint32_t m)
{
    uint64_t r = 1, x = b % m;
    for (; e; e >>= 1, x = x * x % m)
        if (e & 1)
            r = r * x % m;
    return (uint32_t)r;
}

void rsa2048_make(rsa2048 *k, const void *seed, size_t seedn)
{
    drbg g;
    memset(&g, 0, sizeof g);
    g.n = seedn < 64 ? seedn : 64;
    memcpy(g.seed, seed, g.n);
    uint32_t p[WMAX] = {0}, q[WMAX] = {0}, n[2 * WMAX], phi[2 * WMAX], one[WMAX] = {1};
    do {
        make_prime(&g, p);
        make_prime(&g, q);
    } while (!cmp(p, q, 32));
    mul(n, p, q, 32);
    sub(p, p, one, 32);
    sub(q, q, one, 32);
    mul(phi, p, q, 32);
    /* d = (k phi + 1) / e with k phi = -1 mod e: k = -(phi mod e)^-1 mod e, e prime */
    const uint32_t e = 65537, r = mod_small(phi, 64, e), kk = (e - powmod32(r, e - 2, e)) % e;
    uint32_t t[WMAX + 1];
    uint64_t c = 1;
    for (int i = 0; i < 64; i++) {
        c += (uint64_t)phi[i] * kk;
        t[i] = (uint32_t)c;
        c >>= 32;
    }
    t[64] = (uint32_t)c;
    uint64_t rem = 0;
    for (int i = 64; i >= 0; i--) {
        uint64_t cur = rem << 32 | t[i];
        t[i] = (uint32_t)(cur / e);
        rem = cur % e;
    }
    to_be(k->n, 256, n);
    to_be(k->d, 256, t);
    k->e = e;
}
