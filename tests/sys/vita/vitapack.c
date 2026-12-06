/* SPDX-License-Identifier: GPL-3.0-or-later */
/* vitapack: the loader tests' Vita modules, made from an ELF32 that ld.lld linked from this directory's assembly.

   vitapack exec|relexec self|selfz|elf IN.elf OUT

   The output's e_type is ET_SCE_EXEC (0xFE00) or ET_SCE_RELEXEC (0xFE04); its e_entry names the module info as the
   Vita's do (the top two bits the segment, the rest the offset in it) from the symbol __sce_modinfo; the bytes from
   __sce_rela_start to __sce_rela_end, when the input has them, are a PT_SCE_RELA program header (0x60000000). The
   PT_LOAD headers are the input's, and no section headers are kept. "elf" writes that ELF; "self" wraps it in a SELF
   ("SCE\0", version 3; the ELF header at 0xA0, the program headers after it, the segment infos at 0x58's offset: each
   segment's offset, length, compression 1 and encryption 2, plain), as the PS Vita developer wiki's "SELF File Format"
   describes; "selfz" compresses the first segment as a zlib stream of stored DEFLATE blocks (RFC 1950, 1951:
   compression 2). Our own fixtures only.

   vitapack trp IN.sfm OUT

   writes a trophy pack (TROPHY.TRP: big-endian, the magic 0xDCA24D00, version 1, the file's size, one entry, the
   entry size 0x40; from 0x40 the entry: its name TROPCONF.SFM in 32 bytes, its offset and size as 64 bits; then the
   file at 0x80), the layout the HLE reads (src/sys/vita/hle/trophy.lisp) holding the given TROPCONF.SFM.

   vitapack sfo TITLE OUT

   writes a param.sfo ("\0PSF", version 1.1, one entry: the key TITLE_ID, a UTF-8 string, TITLE).

   vitapack vpk OUT FLAGS:NAME=FILE... | FLAGS:NAME/...

   writes a VPK, a zip as APPNOTE.TXT 6.3.10 lays it out (its local headers, the central directory, its end
   record): each member NAME holding FILE (a folder without one), stored, or with the flag d deflated as stored
   DEFLATE blocks; the flag x writes its CRC-32 wrong (- no flag). A name is written as given, "../x" too. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char* in;
static size_t in_size;
static unsigned char out[1 << 20];
static size_t out_size;

static uint32_t rd16(size_t o) { return (uint32_t)in[o] | (uint32_t)in[o + 1] << 8; }
static uint32_t rd32(size_t o) { return rd16(o) | rd16(o + 2) << 16; }
static void wr16(size_t o, uint32_t v) { out[o] = (unsigned char)v, out[o + 1] = (unsigned char)(v >> 8); }
static void wr32(size_t o, uint32_t v) { wr16(o, v & 0xffff), wr16(o + 2, v >> 16); }
static void wr64(size_t o, uint64_t v) { wr32(o, (uint32_t)v), wr32(o + 4, (uint32_t)(v >> 32)); }
static void die(const char* why) {
    fprintf(stderr, "vitapack: %s\n", why);
    exit(1);
}

/* the value of symbol NAME, 1 when found */
static int symbol(const char* name, uint32_t* value) {
    uint32_t shoff = rd32(32), shnum = rd16(48), i;
    for (i = 0; i < shnum; i++) {
        size_t sh = shoff + i * 40;
        if (rd32(sh + 4) == 2) { /* SHT_SYMTAB */
            uint32_t off = rd32(sh + 16), size = rd32(sh + 20), str = rd32(shoff + rd32(sh + 24) * 40 + 16), k;
            for (k = 0; k < size; k += 16)
                if (!strcmp((const char*)in + str + rd32(off + k), name)) {
                    *value = rd32(off + k + 4);
                    return 1;
                }
        }
    }
    return 0;
}

/* the file offset of virtual address VA in a PT_LOAD */
static size_t file_of(uint32_t va) {
    uint32_t phoff = rd32(28), phnum = rd16(44), i;
    for (i = 0; i < phnum; i++) {
        size_t ph = phoff + i * 32;
        if (rd32(ph) == 1 && va >= rd32(ph + 8) && va - rd32(ph + 8) < rd32(ph + 16)) return rd32(ph + 4) + va - rd32(ph + 8);
    }
    die("an address outside the segments");
    return 0;
}

static uint32_t adler32(const unsigned char* p, size_t n) {
    uint32_t a = 1, b = 0;
    size_t i;
    for (i = 0; i < n; i++) a = (a + p[i]) % 65521, b = (b + a) % 65521;
    return b << 16 | a;
}

/* N bytes at P as a zlib stream of stored blocks at OUT + AT -> its length */
static size_t zlib_stored(const unsigned char* p, size_t n, size_t at) {
    size_t o = at, done = 0;
    uint32_t a = adler32(p, n);
    out[o++] = 0x78, out[o++] = 0x01;
    do {
        size_t k = n - done > 65535 ? 65535 : n - done;
        out[o++] = done + k == n ? 1 : 0;
        wr16(o, (uint32_t)k), wr16(o + 2, (uint32_t)(~k & 0xffff)), o += 4;
        memcpy(out + o, p + done, k), o += k, done += k;
    } while (done < n);
    out[o++] = (unsigned char)(a >> 24), out[o++] = (unsigned char)(a >> 16), out[o++] = (unsigned char)(a >> 8);
    out[o++] = (unsigned char)a;
    return o - at;
}

static void wbe(size_t o, uint64_t v, int n) {
    while (n--) out[o + (size_t)n] = (unsigned char)v, v >>= 8;
}
static int trp(const char* from, const char* to) {
    FILE* f = fopen(from, "rb");
    size_t n;
    if (!f) die("cannot read the input");
    n = fread(out + 0x80, 1, sizeof out - 0x80, f);
    fclose(f);
    wbe(0, 0xdca24d00u, 4), wbe(4, 1, 4), wbe(8, 0x80 + n, 8), wbe(16, 1, 4), wbe(20, 0x40, 4);
    memcpy(out + 0x40, "TROPCONF.SFM", 12);
    wbe(0x60, 0x80, 8), wbe(0x68, n, 8);
    f = fopen(to, "wb");
    if (!f || fwrite(out, 1, 0x80 + n, f) != 0x80 + n) die("cannot write the output");
    return fclose(f) != 0;
}

/* the CRC-32 of a zip's member: the reflected polynomial EDB88320h, kept and given back inverted */
static uint32_t crc32(const unsigned char* p, size_t n) {
    uint32_t c = 0xffffffffu;
    size_t i;
    int b;
    for (i = 0; i < n; i++)
        for (c ^= p[i], b = 0; b < 8; b++) c = c & 1 ? (c >> 1) ^ 0xedb88320u : c >> 1;
    return ~c;
}

/* a param.sfo whose one entry is TITLE_ID, the TITLE given, at TO */
static int sfo(const char* title, const char* to) {
    FILE* f;
    size_t n = strlen(title) + 1, keys = 20 + 16, data = keys + 12;
    memcpy(out, "\0PSF", 4), wr32(4, 0x101), wr32(8, (uint32_t)keys), wr32(12, (uint32_t)data), wr32(16, 1);
    wr16(20, 0), wr16(22, 0x0204), wr32(24, (uint32_t)n), wr32(28, 16), wr32(32, 0);
    memcpy(out + keys, "TITLE_ID\0\0\0\0", 12);
    memset(out + data, 0, 16), memcpy(out + data, title, n - 1);
    f = fopen(to, "wb");
    if (!f || fwrite(out, 1, data + 16, f) != data + 16) die("cannot write the output");
    return fclose(f) != 0;
}

/* a VPK at TO from SPECS, each FLAGS:NAME=FILE (or FLAGS:NAME/ for a folder): flags d the member deflated (as
   stored DEFLATE blocks), x its CRC-32 written wrong, - none */
static int vpk(const char* to, int n, char** specs) {
    static unsigned char dir[1 << 16];
    size_t o = 0, d = 0;
    int i;
    FILE* f;
    for (i = 0; i < n; i++) {
        char* spec = specs[i];
        char* colon = strchr(spec, ':');
        char *name = colon ? colon + 1 : spec, *eq = strchr(name, '=');
        int deflate = colon && memchr(spec, 'd', (size_t)(colon - spec)), bad = colon && memchr(spec, 'x', (size_t)(colon - spec));
        size_t nlen = eq ? (size_t)(eq - name) : strlen(name), size = 0, csize, k;
        unsigned char* data = NULL;
        uint32_t crc;
        if (eq) {
            f = fopen(eq + 1, "rb");
            if (!f) die("cannot read a member's file");
            data = malloc(1 << 18);
            size = fread(data, 1, 1 << 18, f);
            fclose(f);
        }
        crc = crc32(data ? data : (const unsigned char*)"", size) ^ (bad ? 1u : 0u);
        /* the local header */
        wr32(o, 0x04034b50), wr16(o + 4, 20), wr16(o + 6, 0), wr16(o + 8, deflate ? 8 : 0), wr32(o + 10, 0);
        wr32(o + 14, crc), wr32(o + 22, (uint32_t)size), wr16(o + 26, (uint32_t)nlen), wr16(o + 28, 0);
        memcpy(out + o + 30, name, nlen);
        k = o + 30 + nlen;
        if (deflate) { /* stored DEFLATE blocks: the zlib stream's, without its header and Adler-32 */
            size_t z = zlib_stored(data ? data : (const unsigned char*)"", size, k);
            memmove(out + k, out + k + 2, z - 6);
            csize = z - 6;
        } else {
            if (size) memcpy(out + k, data, size);
            csize = size;
        }
        wr32(o + 18, (uint32_t)csize);
        /* its central directory entry */
        memset(dir + d, 0, 46);
        dir[d] = 0x50, dir[d + 1] = 0x4b, dir[d + 2] = 1, dir[d + 3] = 2;
        memcpy(dir + d + 4, out + o + 4, 26); /* the versions to the lengths, as the local header has them */
        dir[d + 4] = 20, dir[d + 5] = 0, dir[d + 6] = 20, dir[d + 7] = 0;
        memcpy(dir + d + 8, out + o + 6, 24);
        dir[d + 42] = (unsigned char)o, dir[d + 43] = (unsigned char)(o >> 8), dir[d + 44] = (unsigned char)(o >> 16);
        memcpy(dir + d + 46, name, nlen);
        d += 46 + nlen;
        o = k + csize;
        free(data);
    }
    memcpy(out + o, dir, d);
    wr32(o + d, 0x06054b50), wr16(o + d + 4, 0), wr16(o + d + 6, 0), wr16(o + d + 8, (uint32_t)n);
    wr16(o + d + 10, (uint32_t)n), wr32(o + d + 12, (uint32_t)d), wr32(o + d + 16, (uint32_t)o), wr16(o + d + 20, 0);
    f = fopen(to, "wb");
    if (!f || fwrite(out, 1, o + d + 22, f) != o + d + 22) die("cannot write the output");
    return fclose(f) != 0;
}

int main(int argc, char** argv) {
    FILE* f;
    uint32_t type, modinfo, rs = 0, re = 0, phoff, phnum, i, n = 0, seg = 0, ph_src[16];
    int self, zlib, rela;
    size_t elf_at, ph_at, info_at, data_at;
    if (argc == 4 && !strcmp(argv[1], "trp")) return trp(argv[2], argv[3]);
    if (argc == 4 && !strcmp(argv[1], "sfo")) return sfo(argv[2], argv[3]);
    if (argc >= 4 && !strcmp(argv[1], "vpk")) return vpk(argv[2], argc - 3, argv + 3);
    if (argc != 5) die("usage: vitapack exec|relexec self|selfz|elf IN.elf OUT, vitapack trp IN.sfm OUT, vitapack sfo TITLE OUT, "
            "vitapack vpk OUT FLAGS:NAME=FILE...");
    type = !strcmp(argv[1], "exec") ? 0xfe00 : 0xfe04;
    self = strcmp(argv[2], "elf") != 0, zlib = !strcmp(argv[2], "selfz");
    f = fopen(argv[3], "rb");
    if (!f) die("cannot read the input");
    in = malloc(1 << 20);
    in_size = fread(in, 1, 1 << 20, f);
    fclose(f);
    if (in_size < 52 || memcmp(in, "\177ELF\1\1", 6)) die("not an ELF32");
    if (!symbol("__sce_modinfo", &modinfo)) die("no __sce_modinfo");
    rela = symbol("__sce_rela_start", &rs) && symbol("__sce_rela_end", &re) && re > rs;
    phoff = rd32(28), phnum = rd16(44);
    for (i = 0; i < phnum && n < 15; i++)
        if (rd32(phoff + i * 32) == 1) ph_src[n++] = phoff + i * 32;
    /* the module info's segment */
    for (i = 0; i < n; i++)
        if (modinfo >= rd32(ph_src[i] + 8) && modinfo - rd32(ph_src[i] + 8) < rd32(ph_src[i] + 20)) seg = i;
    /* the layout: SELF header (0xA0), the ELF header, the program headers, the segment infos, the bytes */
    elf_at = self ? 0xa0 : 0;
    ph_at = elf_at + 52;
    info_at = ph_at + (n + (uint32_t)rela) * 32;
    data_at = (info_at + (self ? (n + (uint32_t)rela) * 32 : 0) + 15) & ~(size_t)15;
    memcpy(out + elf_at, in, 52);
    wr16(elf_at + 16, type);
    wr32(elf_at + 24, seg << 30 | (modinfo - rd32(ph_src[seg] + 8)));
    wr32(elf_at + 28, (uint32_t)(ph_at - elf_at));
    wr32(elf_at + 32, 0);
    wr16(elf_at + 44, n + (uint32_t)rela);
    wr16(elf_at + 46, 0), wr16(elf_at + 48, 0), wr16(elf_at + 50, 0);
    out_size = data_at;
    for (i = 0; i < n + (uint32_t)rela; i++) {
        size_t ph = ph_at + i * 32, src_off, len, stored;
        uint32_t filesz;
        if (i < n) {
            memcpy(out + ph, in + ph_src[i], 32);
            src_off = rd32(ph_src[i] + 4), filesz = rd32(ph_src[i] + 16);
        } else {
            memset(out + ph, 0, 32);
            wr32(ph, 0x60000000);
            src_off = file_of(rs), filesz = re - rs;
            wr32(ph + 16, filesz), wr32(ph + 28, 16);
        }
        if (src_off + filesz > in_size) die("a segment outside the input");
        /* its bytes; the ELF's own offset is where they are in the plain ELF */
        wr32(ph + 4, (uint32_t)(out_size - elf_at));
        if (zlib && i == 0) {
            len = zlib_stored(in + src_off, filesz, out_size);
        } else {
            memcpy(out + out_size, in + src_off, filesz);
            len = filesz;
        }
        stored = out_size;
        out_size = (out_size + len + 15) & ~(size_t)15;
        if (self) {
            size_t s = info_at + i * 32;
            wr64(s, stored), wr64(s + 8, len), wr64(s + 16, zlib && i == 0 ? 2 : 1), wr64(s + 24, 2);
        }
    }
    if (self) {
        memcpy(out, "SCE\0", 4);
        wr32(4, 3), wr16(8, 0xc0), wr16(10, 1);
        wr64(0x10, data_at), wr64(0x18, out_size - elf_at), wr64(0x20, out_size);
        wr64(0x30, 4), wr64(0x40, elf_at), wr64(0x48, ph_at), wr64(0x58, info_at);
    }
    f = fopen(argv[4], "wb");
    if (!f || fwrite(out, 1, out_size, f) != out_size || fclose(f)) die("cannot write the output");
    free(in);
    return 0;
}
