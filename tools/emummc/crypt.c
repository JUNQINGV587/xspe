/* SPDX-License-Identifier: GPL-3.0-or-later */
/* crypt.c - AES-128 from FIPS 197 ([FIPS197]): the S-box made from its definition (the inverse in GF(2^8) mod
   x^8+x^4+x^3+x+1, then the affine map with 63h), the round functions of its section 5. XTS as IEEE 1619 (the tweak
   multiplied by x in GF(2^128), feedback 87h) with the Switch's tweak, the sector index big-endian ([SWITCHBREW]).
   SHA-256 from FIPS 180-4 ([FIPS180]): its constants made from their definition (the first 32 bits of the
   fractional parts of the square and cube roots of the first primes), checked against sha256(1) by the test
   tools_emummc. The CRC-32 is the reflected polynomial EDB88320h with all-ones in and out, as a GPT's ([UEFI]). */
#include "crypt.h"

#include <math.h>
#include <string.h>

static uint8_t sbox[256], isbox[256];
static int tables_made;

static uint8_t xtime(uint8_t a) { return (uint8_t)((a << 1) ^ ((a & 0x80) ? 0x1B : 0)); }

static uint8_t gmul(uint8_t a, uint8_t b)
{
    uint8_t p = 0;
    while (b) {
        if (b & 1)
            p ^= a;
        a = xtime(a);
        b >>= 1;
    }
    return p;
}

static uint8_t rotl8(uint8_t x, int n) { return (uint8_t)((x << n) | (x >> (8 - n))); }

static void make_tables(void)
{
    for (int i = 0; i < 256; i++) {
        uint8_t inv = 0;
        for (int j = 1; i && j < 256; j++)
            if (gmul((uint8_t)i, (uint8_t)j) == 1) {
                inv = (uint8_t)j;
                break;
            }
        uint8_t s = (uint8_t)(inv ^ rotl8(inv, 1) ^ rotl8(inv, 2) ^ rotl8(inv, 3) ^ rotl8(inv, 4) ^ 0x63);
        sbox[i] = s;
        isbox[s] = (uint8_t)i;
    }
    tables_made = 1;
}

void aes128_init(aes128 *a, const uint8_t key[16])
{
    if (!tables_made)
        make_tables();
    uint8_t w[44][4];
    memcpy(w, key, 16);
    uint8_t rcon = 1;
    for (int i = 4; i < 44; i++) {
        uint8_t t[4];
        memcpy(t, w[i - 1], 4);
        if (i % 4 == 0) {
            uint8_t t0 = t[0];
            t[0] = (uint8_t)(sbox[t[1]] ^ rcon);
            t[1] = sbox[t[2]];
            t[2] = sbox[t[3]];
            t[3] = sbox[t0];
            rcon = xtime(rcon);
        }
        for (int k = 0; k < 4; k++)
            w[i][k] = (uint8_t)(w[i - 4][k] ^ t[k]);
    }
    memcpy(a->rk, w, sizeof a->rk);
}

static void add_key(uint8_t b[16], const uint8_t k[16])
{
    for (int i = 0; i < 16; i++)
        b[i] ^= k[i];
}

/* the state is column-major: byte r + 4c is row r, column c */
static void shift_rows(uint8_t b[16], int inverse)
{
    uint8_t t[16];
    for (int r = 0; r < 4; r++)
        for (int c = 0; c < 4; c++) {
            if (inverse)
                t[r + 4 * ((c + r) % 4)] = b[r + 4 * c];
            else
                t[r + 4 * c] = b[r + 4 * ((c + r) % 4)];
        }
    memcpy(b, t, 16);
}

static void mix_columns(uint8_t b[16])
{
    for (int c = 0; c < 4; c++) {
        uint8_t *s = b + 4 * c, a0 = s[0], a1 = s[1], a2 = s[2], a3 = s[3];
        s[0] = (uint8_t)(xtime(a0) ^ xtime(a1) ^ a1 ^ a2 ^ a3);
        s[1] = (uint8_t)(a0 ^ xtime(a1) ^ xtime(a2) ^ a2 ^ a3);
        s[2] = (uint8_t)(a0 ^ a1 ^ xtime(a2) ^ xtime(a3) ^ a3);
        s[3] = (uint8_t)(xtime(a0) ^ a0 ^ a1 ^ a2 ^ xtime(a3));
    }
}

static void inv_mix_columns(uint8_t b[16])
{
    for (int c = 0; c < 4; c++) {
        uint8_t *s = b + 4 * c, a0 = s[0], a1 = s[1], a2 = s[2], a3 = s[3];
        s[0] = (uint8_t)(gmul(a0, 14) ^ gmul(a1, 11) ^ gmul(a2, 13) ^ gmul(a3, 9));
        s[1] = (uint8_t)(gmul(a0, 9) ^ gmul(a1, 14) ^ gmul(a2, 11) ^ gmul(a3, 13));
        s[2] = (uint8_t)(gmul(a0, 13) ^ gmul(a1, 9) ^ gmul(a2, 14) ^ gmul(a3, 11));
        s[3] = (uint8_t)(gmul(a0, 11) ^ gmul(a1, 13) ^ gmul(a2, 9) ^ gmul(a3, 14));
    }
}

void aes128_enc(const aes128 *a, uint8_t b[16])
{
    add_key(b, a->rk[0]);
    for (int r = 1; r <= 10; r++) {
        for (int i = 0; i < 16; i++)
            b[i] = sbox[b[i]];
        shift_rows(b, 0);
        if (r < 10)
            mix_columns(b);
        add_key(b, a->rk[r]);
    }
}

void aes128_dec(const aes128 *a, uint8_t b[16])
{
    add_key(b, a->rk[10]);
    for (int r = 9; r >= 0; r--) {
        shift_rows(b, 1);
        for (int i = 0; i < 16; i++)
            b[i] = isbox[b[i]];
        add_key(b, a->rk[r]);
        if (r > 0)
            inv_mix_columns(b);
    }
}

void aes128_ctr(const aes128 *a, const uint8_t ctr[16], uint8_t *buf, size_t n)
{
    uint8_t c[16], ks[16];
    memcpy(c, ctr, 16);
    for (size_t off = 0; off < n; off += 16) {
        memcpy(ks, c, 16);
        aes128_enc(a, ks);
        for (size_t i = 0; i < 16 && off + i < n; i++)
            buf[off + i] ^= ks[i];
        for (int i = 15; i >= 0 && ++c[i] == 0; i--)
            ;
    }
}

void xts128_init(xts128 *x, const uint8_t key[32])
{
    aes128_init(&x->data, key);
    aes128_init(&x->tweak, key + 16);
}

static void xts128_run(const xts128 *x, uint64_t sec, size_t secsz, uint8_t *buf, size_t n, int enc)
{
    for (size_t s = 0; s < n / secsz; s++, sec++) {
        uint8_t t[16] = {0};
        for (int i = 0; i < 8; i++)
            t[15 - i] = (uint8_t)(sec >> (8 * i));
        aes128_enc(&x->tweak, t);
        for (size_t off = 0; off < secsz; off += 16) {
            uint8_t *blk = buf + s * secsz + off;
            for (int i = 0; i < 16; i++)
                blk[i] ^= t[i];
            if (enc)
                aes128_enc(&x->data, blk);
            else
                aes128_dec(&x->data, blk);
            for (int i = 0; i < 16; i++)
                blk[i] ^= t[i];
            /* t times x: little-endian over the 16 bytes */
            uint8_t carry = (uint8_t)(t[15] >> 7);
            for (int i = 15; i > 0; i--)
                t[i] = (uint8_t)((t[i] << 1) | (t[i - 1] >> 7));
            t[0] = (uint8_t)((t[0] << 1) ^ (carry ? 0x87 : 0));
        }
    }
}

void xts128_enc(const xts128 *x, uint64_t sec, size_t secsz, uint8_t *buf, size_t n)
{
    xts128_run(x, sec, secsz, buf, n, 1);
}

void xts128_dec(const xts128 *x, uint64_t sec, size_t secsz, uint8_t *buf, size_t n)
{
    xts128_run(x, sec, secsz, buf, n, 0);
}

/* SHA-256 */
static uint32_t sha_k[64], sha_h0[8];
static int sha_made;

static uint32_t frac32(long double v) { return (uint32_t)((v - floorl(v)) * 4294967296.0L); }

static void sha_tables(void)
{
    int n = 0;
    for (int p = 2; n < 64; p++) {
        int prime = 1;
        for (int d = 2; d * d <= p; d++)
            if (p % d == 0)
                prime = 0;
        if (!prime)
            continue;
        if (n < 8)
            sha_h0[n] = frac32(sqrtl((long double)p));
        sha_k[n++] = frac32(cbrtl((long double)p));
    }
    sha_made = 1;
}

#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))

static void sha_block(uint32_t h[8], const uint8_t *p)
{
    uint32_t w[64];
    for (int i = 0; i < 16; i++)
        w[i] = (uint32_t)p[4 * i] << 24 | (uint32_t)p[4 * i + 1] << 16 | (uint32_t)p[4 * i + 2] << 8 | p[4 * i + 3];
    for (int i = 16; i < 64; i++) {
        uint32_t s0 = ROR(w[i - 15], 7) ^ ROR(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = ROR(w[i - 2], 17) ^ ROR(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
        uint32_t t1 = hh + (ROR(e, 6) ^ ROR(e, 11) ^ ROR(e, 25)) + ((e & f) ^ (~e & g)) + sha_k[i] + w[i];
        uint32_t t2 = (ROR(a, 2) ^ ROR(a, 13) ^ ROR(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
    }
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
    h[5] += f;
    h[6] += g;
    h[7] += hh;
}

void sha256(const void *data, size_t n, uint8_t out[32])
{
    if (!sha_made)
        sha_tables();
    uint32_t h[8];
    memcpy(h, sha_h0, sizeof h);
    const uint8_t *p = data;
    size_t i = 0;
    for (; i + 64 <= n; i += 64)
        sha_block(h, p + i);
    uint8_t tail[128] = {0};
    size_t r = n - i;
    memcpy(tail, p + i, r);
    tail[r] = 0x80;
    size_t tl = r + 9 <= 64 ? 64 : 128;
    uint64_t bits = (uint64_t)n * 8;
    for (int k = 0; k < 8; k++)
        tail[tl - 1 - k] = (uint8_t)(bits >> (8 * k));
    for (size_t k = 0; k < tl; k += 64)
        sha_block(h, tail + k);
    for (int k = 0; k < 8; k++) {
        out[4 * k] = (uint8_t)(h[k] >> 24);
        out[4 * k + 1] = (uint8_t)(h[k] >> 16);
        out[4 * k + 2] = (uint8_t)(h[k] >> 8);
        out[4 * k + 3] = (uint8_t)h[k];
    }
}

uint32_t crc32(const void *data, size_t n)
{
    static uint32_t tab[256];
    if (!tab[1])
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i;
            for (int k = 0; k < 8; k++)
                c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            tab[i] = c;
        }
    uint32_t c = 0xFFFFFFFFu;
    const uint8_t *p = data;
    for (size_t i = 0; i < n; i++)
        c = tab[(c ^ p[i]) & 0xFF] ^ (c >> 8);
    return c ^ 0xFFFFFFFFu;
}

/* GHASH's multiplication in GF(2^128) ([SP800-38D] algorithm 1: bits numbered from the first byte's top bit, R =
   E1h followed by zeros) */
static void gf128_mul(uint8_t x[16], const uint8_t h[16])
{
    uint8_t z[16] = {0}, v[16];
    memcpy(v, h, 16);
    for (int i = 0; i < 128; i++) {
        if (x[i / 8] >> (7 - i % 8) & 1)
            for (int j = 0; j < 16; j++)
                z[j] ^= v[j];
        int lsb = v[15] & 1;
        for (int j = 15; j > 0; j--)
            v[j] = (uint8_t)(v[j] >> 1 | v[j - 1] << 7);
        v[0] >>= 1;
        if (lsb)
            v[0] ^= 0xE1;
    }
    memcpy(x, z, 16);
}

/* X = GHASH over N bytes of P, zero-padded to blocks */
static void ghash_blocks(uint8_t x[16], const uint8_t h[16], const uint8_t *p, size_t n)
{
    for (size_t off = 0; off < n; off += 16) {
        for (size_t i = 0; i < 16 && off + i < n; i++)
            x[i] ^= p[off + i];
        gf128_mul(x, h);
    }
}

static void ghash_lengths(uint8_t x[16], const uint8_t h[16], uint64_t abits, uint64_t cbits)
{
    uint8_t l[16];
    for (int i = 0; i < 8; i++) {
        l[7 - i] = (uint8_t)(abits >> (8 * i));
        l[15 - i] = (uint8_t)(cbits >> (8 * i));
    }
    ghash_blocks(x, h, l, 16);
}

void aes128_gmac(const aes128 *a, const uint8_t iv[16], const void *aad, size_t n, uint8_t tag[16])
{
    uint8_t h[16] = {0}, j0[16] = {0}, s[16] = {0};
    aes128_enc(a, h);
    ghash_blocks(j0, h, iv, 16); /* an IV of 16 bytes: J0 = GHASH(IV, 0^64 || [128]64) */
    ghash_lengths(j0, h, 0, 128);
    ghash_blocks(s, h, aad, n);
    ghash_lengths(s, h, 8 * (uint64_t)n, 0);
    aes128_enc(a, j0);
    for (int i = 0; i < 16; i++)
        tag[i] = s[i] ^ j0[i];
}
