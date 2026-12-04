/* SPDX-License-Identifier: GPL-3.0-or-later */
/* image.h - a disk image made of extents (bytes in memory or of a host file, encrypted or not) over an optional
   base image, with sector patches, written as an Android sparse image (tools/emummc) */
#ifndef EMUMMC_IMAGE_H
#define EMUMMC_IMAGE_H

#include "crypt.h"

#include <stdint.h>
#include <stdio.h>

typedef struct {
    uint64_t off, len;   /* in the image; LEN a multiple of 4 KiB */
    uint8_t *mem;        /* the bytes, owned; or NULL: */
    const char *path;    /* FILE bytes FOFF.. of this host file, FN of them, zeros after */
    uint64_t foff, fn;
    int enc;             /* XTS with KEY, 4000h-byte sectors numbered from XBASE */
    uint8_t key[32];
    uint64_t xbase;
} extent;

typedef struct {
    uint64_t off;        /* 512-byte sector of the base image */
    uint8_t d[512];
} patch;

typedef struct image {
    extent *e;
    size_t n, cap;
    patch *p;
    size_t np, pcap;
    uint64_t size;       /* the image's size */
    FILE *base;          /* the base image, its bytes first (zero blocks not stored) */
    uint64_t base_size;
} image;

void img_mem(image *img, uint64_t off, uint8_t *buf, uint64_t len, const uint8_t *key, uint64_t xbase);
void img_file(image *img, uint64_t off, const char *path, uint64_t foff, uint64_t fn, uint64_t len,
              const uint8_t *key, uint64_t xbase);
/* the base image's bytes, with the patches */
int img_read_base(image *img, uint64_t off, void *buf, size_t n);
/* the 512 bytes of base sector OFF to change */
uint8_t *img_patch(image *img, uint64_t off);
int img_write_simg(image *img, const char *out, char *err, size_t errn);
/* the image as a raw file (holes where nothing is written) */
int img_write_raw(image *img, const char *out, char *err, size_t errn);

#endif
