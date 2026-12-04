/* SPDX-License-Identifier: GPL-3.0-or-later */
/* fat32.h - make a FAT32 volume from a tree of folders and host files, and add a small file to one that exists
   (tools/emummc) */
#ifndef EMUMMC_FAT32_H
#define EMUMMC_FAT32_H

#include "image.h"

#include <stdint.h>

typedef struct fat_node {
    char *name;
    int dir;
    const char *src;      /* a file: the host file of its bytes */
    uint64_t size;
    struct fat_node *kids, *last, *next, *parent;
    uint32_t clus, nclus; /* placed */
    uint8_t *buf;         /* a folder: its entries */
} fat_node;

fat_node *fat_root(void);
fat_node *fat_dir(fat_node *parent, const char *name);   /* the folder NAME in PARENT, made when missing */
fat_node *fat_file(fat_node *parent, const char *name, const char *src, uint64_t size);

/* place ROOT's tree on a volume of SIZE bytes (a multiple of 16 KiB) with clusters of CLUS bytes (16 KiB or a
   multiple when encrypted), its metadata
   aligned to 16 KiB, and add its extents to IMG at BASE (encrypted with XTS when KEY is not NULL: 4000h-byte sectors
   numbered from the volume's start); 0, or -1 with a message in ERR */
int fat_make(image *img, uint64_t base, uint64_t size, uint32_t clus, const uint8_t *key, fat_node *root,
             const char *label, char *err, size_t errn);

/* add the file DIR/NAME holding DATA (at most one cluster) to the FAT32 volume at BASE of IMG's base image, as
   patches of IMG; an existing file of that name is replaced; names are 8.3 (an upper-case short name, marked
   lower-case as Windows does) */
int fat_put(image *img, uint64_t base, const char *dir, const char *name, const void *data, uint32_t n, char *err,
            size_t errn);

#endif
