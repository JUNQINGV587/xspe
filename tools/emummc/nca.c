/* SPDX-License-Identifier: GPL-3.0-or-later */
/* nca.c - an NCA as [SWITCHBREW] "NCA" gives it: the first C00h bytes AES-XTS with header_key, 200h-byte sectors
   numbered from 0; magic NCA3 at 200h, ContentType at 205h, KeyGenerationOld at 206h, the key area's key index at
   207h, ProgramId at 210h, KeyGeneration at 220h, the rights id at 230h, the sections (start and end in 200h-byte
   units) at 240h, the encrypted key area at 300h; the section headers from 400h, 200h each (FsType at 2, HashType at
   3, EncryptionType at 4). The key area is decrypted with key_area_key_<application|ocean|system>_NN, NN the
   master key revision, the larger generation less one. An AES-CTR section's counter, its upper 8 bytes the section
   header's 8 bytes at 140h in reverse order, its lower 8 the big-endian offset in the file over 16, and the IVFC
   header at 8 of a RomFS section's header, its six levels (offset, size, block size) from 18h, the data at the
   last's offset, are as [HACTOOL]'s nca.c and ivfc.h have them; so is the RomFS's 50h-byte header (header size,
   the directory hash and meta tables, the file hash and meta tables, the data offset, each 8 bytes) and its
   entries: a directory (parent, sibling, child directory, child file, hash, name size, name), a file (parent,
   sibling, offset and size 8 bytes each, hash, name size, name), FFFFFFFFh for none. Facts only: no code of
   either is in this file. */
#include "nca.h"

#include <ctype.h>
#include <stdlib.h>
#include <string.h>

static int hexval(int c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    c = tolower(c);
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    return -1;
}

int keys_load(keyset *k, const char *path)
{
    FILE *f = fopen(path, "r");
    if (!f)
        return -1;
    memset(k, 0, sizeof *k);
    char line[2048];
    size_t cap = 0;
    while (fgets(line, sizeof line, f)) {
        char *eq = strchr(line, '=');
        if (!eq)
            continue;
        char *ne = eq;
        while (ne > line && isspace((unsigned char)ne[-1]))
            ne--;
        char *ns = line;
        while (ns < ne && isspace((unsigned char)*ns))
            ns++;
        char *v = eq + 1;
        while (isspace((unsigned char)*v))
            v++;
        uint8_t buf[1024];
        size_t n = 0;
        while (hexval(v[0]) >= 0 && hexval(v[1]) >= 0 && n < sizeof buf) {
            buf[n++] = (uint8_t)(hexval(v[0]) << 4 | hexval(v[1]));
            v += 2;
        }
        if (ne == ns || n == 0)
            continue;
        if (k->n == cap) {
            cap = cap ? 2 * cap : 64;
            k->names = realloc(k->names, cap * sizeof *k->names);
            k->vals = realloc(k->vals, cap * sizeof *k->vals);
            k->lens = realloc(k->lens, cap * sizeof *k->lens);
        }
        k->names[k->n] = malloc((size_t)(ne - ns) + 1);
        memcpy(k->names[k->n], ns, (size_t)(ne - ns));
        k->names[k->n][ne - ns] = 0;
        for (char *p = k->names[k->n]; *p; p++)
            *p = (char)tolower((unsigned char)*p);
        k->vals[k->n] = malloc(n);
        memcpy(k->vals[k->n], buf, n);
        k->lens[k->n++] = n;
    }
    fclose(f);
    return 0;
}

const uint8_t *keys_get(const keyset *k, const char *name, size_t n)
{
    for (size_t i = 0; i < k->n; i++)
        if (!strcmp(k->names[i], name))
            return k->lens[i] == n ? k->vals[i] : NULL;
    return NULL;
}

static uint32_t le32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t le64(const uint8_t *p) { return le32(p) | (uint64_t)le32(p + 4) << 32; }

int nca_open(nca *c, const char *path, const keyset *k, char *err, size_t errn)
{
    memset(c, 0, sizeof *c);
    snprintf(c->path, sizeof c->path, "%s", path);
    const uint8_t *hk = keys_get(k, "header_key", 32);
    if (!hk) {
        snprintf(err, errn, "the keys file has no header_key (32 bytes)");
        return -1;
    }
    c->f = fopen(path, "rb");
    if (!c->f || fread(c->hdr, 1, sizeof c->hdr, c->f) != sizeof c->hdr) {
        snprintf(err, errn, "cannot read an NCA header");
        nca_close(c);
        return -1;
    }
    xts128 x;
    xts128_init(&x, hk);
    xts128_dec(&x, 0, 0x200, c->hdr, sizeof c->hdr);
    if (memcmp(c->hdr + 0x200, "NCA3", 4)) {
        snprintf(err, errn, "not an NCA3 (header_key wrong, or another NCA version)");
        nca_close(c);
        return -1;
    }
    c->type = c->hdr[0x205];
    c->title = le64(c->hdr + 0x210);
    for (int i = 0; i < 16; i++)
        if (c->hdr[0x230 + i]) {
            snprintf(err, errn, "has a rights id (a title key): not system content");
            nca_close(c);
            return -1;
        }
    unsigned gen = c->hdr[0x206] > c->hdr[0x220] ? c->hdr[0x206] : c->hdr[0x220];
    unsigned rev = gen ? gen - 1 : 0;
    static const char *const kind[3] = {"application", "ocean", "system"};
    if (c->hdr[0x207] > 2) {
        snprintf(err, errn, "key area key index %u unknown", c->hdr[0x207]);
        nca_close(c);
        return -1;
    }
    char name[64];
    snprintf(name, sizeof name, "key_area_key_%s_%02x", kind[c->hdr[0x207]], rev);
    const uint8_t *kak = keys_get(k, name, 16);
    if (!kak) {
        snprintf(err, errn, "the keys file has no %s", name);
        nca_close(c);
        return -1;
    }
    aes128 a;
    aes128_init(&a, kak);
    for (int i = 0; i < 4; i++) {
        memcpy(c->keys[i], c->hdr + 0x300 + 16 * i, 16);
        aes128_dec(&a, c->keys[i]);
        c->sec_start[i] = (uint64_t)le32(c->hdr + 0x240 + 16 * i) * 0x200;
        c->sec_end[i] = (uint64_t)le32(c->hdr + 0x244 + 16 * i) * 0x200;
    }
    return 0;
}

void nca_close(nca *c)
{
    if (c->f)
        fclose(c->f);
    c->f = NULL;
}

int nca_read(nca *c, int s, uint64_t off, void *buf, size_t n)
{
    const uint8_t *fh = c->hdr + 0x400 + 0x200 * s;
    uint64_t abs = c->sec_start[s] + off;
    if (c->sec_end[s] <= c->sec_start[s] || abs + n > c->sec_end[s])
        return -1;
    uint8_t et = fh[4];
    if (et != 1 && et != 3)
        return -1; /* XTS and the CTR-Ex (patch) sections are not system content's */
    uint64_t a0 = abs & ~(uint64_t)15;
    size_t pre = (size_t)(abs - a0), m = (pre + n + 15) & ~(size_t)15;
    uint8_t *t = malloc(m);
    if (!t)
        return -1;
    if (fseeko(c->f, (off_t)a0, SEEK_SET) || fread(t, 1, m, c->f) != m) {
        free(t);
        return -1;
    }
    if (et == 3) {
        uint8_t ctr[16];
        for (int j = 0; j < 8; j++)
            ctr[j] = fh[0x140 + 7 - j];
        uint64_t q = a0 >> 4;
        for (int j = 0; j < 8; j++)
            ctr[15 - j] = (uint8_t)(q >> (8 * j));
        aes128 a;
        aes128_init(&a, c->keys[2]);
        aes128_ctr(&a, ctr, t, m);
    }
    memcpy(buf, t + pre, n);
    free(t);
    return 0;
}

typedef struct {
    nca *c;
    int s;
    uint64_t base, dmeta, fmeta, data, dmeta_n, fmeta_n;
    romfs_fn fn;
    void *ud;
    int depth;
} romfs_walker;

static int rw_entry(romfs_walker *w, uint64_t tab, uint64_t tab_n, uint32_t off, size_t fixed, uint8_t *e,
                    char *name)
{
    if ((uint64_t)off + fixed > tab_n || nca_read(w->c, w->s, w->base + tab + off, e, fixed))
        return -1;
    uint32_t nl = le32(e + fixed - 4);
    if (nl > 768 || (uint64_t)off + fixed + nl > tab_n || nca_read(w->c, w->s, w->base + tab + off + fixed, name, nl))
        return -1;
    name[nl] = 0;
    return 0;
}

static int rw_dir(romfs_walker *w, uint32_t dir, const char *prefix)
{
    uint8_t e[0x20];
    char name[800], path[2048];
    if (++w->depth > 64 || rw_entry(w, w->dmeta, w->dmeta_n, dir, 0x18, e, name))
        return -1;
    for (uint32_t f = le32(e + 0xC), n = 0; f != 0xFFFFFFFFu; f = le32(e + 4)) {
        uint8_t fe[0x20];
        char fname[800];
        if (++n > 1000000 || rw_entry(w, w->fmeta, w->fmeta_n, f, 0x20, fe, fname))
            return -1;
        snprintf(path, sizeof path, "%s%s", prefix, fname);
        w->fn(w->ud, path, w->base + w->data + le64(fe + 8), le64(fe + 0x10));
        memcpy(e + 4, fe + 4, 4); /* the next file is this one's sibling */
    }
    if (rw_entry(w, w->dmeta, w->dmeta_n, dir, 0x18, e, name))
        return -1;
    for (uint32_t d = le32(e + 8), n = 0; d != 0xFFFFFFFFu; n++) {
        uint8_t de[0x20];
        char dname[800];
        if (n > 1000000 || rw_entry(w, w->dmeta, w->dmeta_n, d, 0x18, de, dname))
            return -1;
        snprintf(path, sizeof path, "%s%s/", prefix, dname);
        if (rw_dir(w, d, path))
            return -1;
        d = le32(de + 4);
    }
    w->depth--;
    return 0;
}

int romfs_walk(nca *c, int s, romfs_fn fn, void *ud, char *err, size_t errn)
{
    const uint8_t *fh = c->hdr + 0x400 + 0x200 * s;
    if (fh[2] != 0 || fh[3] != 3 || memcmp(fh + 8, "IVFC", 4)) {
        snprintf(err, errn, "section %d is not a RomFS with an IVFC", s);
        return -1;
    }
    romfs_walker w = {c, s, le64(fh + 0x18 + 5 * 0x18), 0, 0, 0, 0, 0, fn, ud, 0};
    uint8_t h[0x50];
    if (nca_read(c, s, w.base, h, sizeof h) || le64(h) != 0x50) {
        snprintf(err, errn, "section %d: no RomFS header", s);
        return -1;
    }
    w.dmeta = le64(h + 0x18);
    w.dmeta_n = le64(h + 0x20);
    w.fmeta = le64(h + 0x38);
    w.fmeta_n = le64(h + 0x40);
    w.data = le64(h + 0x48);
    if (rw_dir(&w, 0, "")) {
        snprintf(err, errn, "section %d: a RomFS table runs out of its bounds", s);
        return -1;
    }
    return 0;
}
