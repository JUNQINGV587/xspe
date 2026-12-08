/* SPDX-License-Identifier: GPL-3.0-or-later */
/* crypt.h - the ciphers and hashes tools/emummc needs: AES-128 ([FIPS197]) in ECB, CTR and XTS with the Switch's
   big-endian tweak ([SWITCHBREW] "Flash Filesystem", "NCA"), GMAC ([SP800-38D]), SHA-256 ([FIPS180]) and the CRC-32
   of a GPT. */
#ifndef EMUMMC_CRYPT_H
#define EMUMMC_CRYPT_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint8_t rk[11][16]; /* the round keys */
} aes128;

void aes128_init(aes128 *a, const uint8_t key[16]);
void aes128_enc(const aes128 *a, uint8_t b[16]);
void aes128_dec(const aes128 *a, uint8_t b[16]);

/* CTR: CTR is the 16-byte big-endian counter of the first block of BUF; it is not changed */
void aes128_ctr(const aes128 *a, const uint8_t ctr[16], uint8_t *buf, size_t n);

/* XTS: KEY is 32 bytes, the data key then the tweak key; BUF holds whole sectors of SECSZ bytes, the first of them
   sector SEC (the tweak is the sector index, big-endian over the 16 bytes) */
typedef struct {
    aes128 data, tweak;
} xts128;

void xts128_init(xts128 *x, const uint8_t key[32]);
void xts128_enc(const xts128 *x, uint64_t sec, size_t secsz, uint8_t *buf, size_t n);
void xts128_dec(const xts128 *x, uint64_t sec, size_t secsz, uint8_t *buf, size_t n);

/* GMAC: AES-GCM's tag over N bytes of AAD and no ciphertext, with a 16-byte IV ([SP800-38D]) */
void aes128_gmac(const aes128 *a, const uint8_t iv[16], const void *aad, size_t n, uint8_t tag[16]);

void sha256(const void *data, size_t n, uint8_t out[32]);
uint32_t crc32(const void *data, size_t n);

#endif
