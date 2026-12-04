/* SPDX-License-Identifier: GPL-3.0-or-later */
/* nca.h - a keys file, an NCA's header and sections, a RomFS's files (tools/emummc) */
#ifndef EMUMMC_NCA_H
#define EMUMMC_NCA_H

#include "crypt.h"

#include <stdint.h>
#include <stdio.h>

/* a keys file: lines "name = hex"; key_get gives the key NAME of N bytes, or NULL */
typedef struct {
    char **names;
    uint8_t **vals;
    size_t *lens;
    size_t n;
} keyset;

int keys_load(keyset *k, const char *path);
const uint8_t *keys_get(const keyset *k, const char *name, size_t n);

typedef struct {
    FILE *f;
    char path[1024];
    uint8_t hdr[0xC00];   /* the header, decrypted */
    uint8_t type;         /* ContentType at 200h + 5 */
    uint64_t title;       /* ProgramId at 210h */
    uint8_t keys[4][16];  /* the key area, decrypted */
    uint64_t sec_start[4], sec_end[4]; /* each section's bytes in the file */
} nca;

/* open PATH: 0, or -1 with a message in ERR */
int nca_open(nca *c, const char *path, const keyset *k, char *err, size_t errn);
void nca_close(nca *c);
/* read N bytes at OFF of section S, decrypted */
int nca_read(nca *c, int s, uint64_t off, void *buf, size_t n);

/* a RomFS in section S: walk its files; FN gets each one's path ("nx/package1") and place in the section */
typedef void (*romfs_fn)(void *ud, const char *path, uint64_t off, uint64_t size);
int romfs_walk(nca *c, int s, romfs_fn fn, void *ud, char *err, size_t errn);

#endif
