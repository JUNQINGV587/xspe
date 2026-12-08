/* SPDX-License-Identifier: GPL-3.0-or-later */
/* rsa.h - an RSA-2048 key pair made from a seed, and modular exponentiation (tools/emummc: the eTicket device key of
   a synthetic calibration) */
#ifndef EMUMMC_RSA_H
#define EMUMMC_RSA_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint8_t n[256], d[256]; /* the modulus and the private exponent, big-endian */
    uint32_t e;             /* the public exponent, 65537 */
} rsa2048;

/* a key pair from SEED (the same seed, the same key): two primes of 1024 bits, each with its two top bits set, from
   SHA-256(SEED || counter), sieved by the odd primes below 2000 and 24 Miller-Rabin rounds; d = e^-1 mod (p-1)(q-1) */
void rsa2048_make(rsa2048 *k, const void *seed, size_t seedn);

/* OUT = A^E mod M, each big-endian: A and M of LEN bytes (LEN a multiple of 4, at most 256, M odd, A < M), E of EN
   bytes */
void rsa_modexp(uint8_t *out, const uint8_t *a, const uint8_t *e, size_t en, const uint8_t *m, size_t len);

#endif
