/* SPDX-License-Identifier: GPL-3.0-or-later
 * test_units.c - vkcost.c's pure parts, on any system and with no GPU (the test vkcost_units): the PCI revision
 * of a Windows PNP device id (mocked ids: this runs on Linux too) and the SHA-256 of --driver's line */
#define VKCOST_TEST
#define main vkcost_main
#include "vkcost.c"
#undef main

static int failed;

static void check(const char *what, int ok, const char *got)
{
    printf("%s %s%s%s\n", ok ? "ok  " : "FAIL", what, ok ? "" : ": ", ok ? "" : got);
    failed |= !ok;
}

int main(int argc, char **argv)
{
    char rev[32] = "";
    int r = pnp_revision("PCI\\VEN_10DE&DEV_2684&SUBSYS_167C10DE&REV_A1\\4&2B8260C3&0&0019", 0x10de, 0x2684, rev,
                         sizeof rev);
    check("the RTX 4090's PNP id gives revision 0xa1", r && !strcmp(rev, "0xa1"), rev);
    r = pnp_revision("PCI\\VEN_1002&DEV_73DF&SUBSYS_E445174B&REV_C5\\6&1A2B3C4D&0&00000019", 0x1002, 0x73df, rev,
                     sizeof rev);
    check("an RX 6700 XT's gives 0xc5", r && !strcmp(rev, "0xc5"), rev);
    strcpy(rev, "unchanged");
    r = pnp_revision("PCI\\VEN_10DE&DEV_2684&SUBSYS_167C10DE&REV_A1\\4&2B8260C3&0&0019", 0x1002, 0x73df, rev,
                     sizeof rev);
    check("another device's id gives none", !r && !strcmp(rev, "unchanged"), rev);
    r = pnp_revision("PCI\\VEN_10DE&DEV_2684&SUBSYS_167C10DE\\4&2B8260C3&0&0019", 0x10de, 0x2684, rev, sizeof rev);
    check("an id without REV_ gives none", !r, rev);

    /* SHA-256 of "abc" (FIPS 180-4's example) and of nothing */
    const char *dir = argc > 1 ? argv[1] : ".";
    char path[512], hex[65];
    snprintf(path, sizeof path, "%s/vkcost-units-abc.bin", dir);
    FILE *f = fopen(path, "wb");
    if (!f || fwrite("abc", 1, 3, f) != 3 || fclose(f)) {
        printf("FAIL cannot write %s\n", path);
        return 1;
    }
    r = sha256_file(path, hex);
    check("sha256(\"abc\")", r && !strcmp(hex, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), hex);
    f = fopen(path, "wb");
    if (f)
        fclose(f);
    r = sha256_file(path, hex);
    check("sha256 of nothing", r && !strcmp(hex, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"), hex);
    remove(path);
    return failed;
}
