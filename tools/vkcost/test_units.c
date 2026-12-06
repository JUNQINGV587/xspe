/* SPDX-License-Identifier: GPL-3.0-or-later
 * test_units.c - vkcost.c's pure parts, on any system and with no GPU (the test vkcost_units): the PCI revision
 * of a Windows PNP device id (mocked ids: this runs on Linux too), the SHA-256 of --driver's line, and
 * --missing-from's case diff against small results folders */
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

/* a results folder's vkcost.csv from case_set_fingerprint()'s lines: a gpu row (and a cpu_record one) for each GPU
 * case, a cpu row for each CPU case, but those whose command is skip_cmd or whose variant is skip_var; GPU rows
 * quoted as vkcost writes them, CPU rows as aggregate.py does (quotes only around a field with a comma) */
typedef struct {
    FILE *f;
    const char *skip_cmd, *skip_var;
    int cases;
} Fake;
static void fake_row(void *ctx, const char *line)
{
    Fake *k = ctx;
    char l[320], *part[5];
    int n = 0;
    snprintf(l, sizeof l, "%s", line);
    for (char *p = l; n < 5; n++) {
        part[n] = p;
        p = strstr(p, " | ");
        if (!p)
            break;
        *p = 0;
        p += 3;
    }
    if ((k->skip_cmd && !strcmp(part[1], k->skip_cmd)) || (k->skip_var && !strcmp(part[2], k->skip_var)))
        return;
    if (!strcmp(part[0], "gpu")) {
        fprintf(k->f, "\"%s\",\"%s\",%s,\"%s\",gpu,16,10.00,9.00,11.00,90,9.50,10.50,3,%d\n", part[1], part[2], part[4],
                part[3], k->cases);
        fprintf(k->f, "\"%s\",\"%s\",%s,\"%s\",cpu_record,16,1.00,1.00,1.00,90,1.00,1.00,3,%d\n", part[1], part[2],
                part[4], part[3], k->cases);
    } else {
        const char *q = strchr(part[2], ',') ? "\"" : "";
        fprintf(k->f, "%s,%s%s%s,0,,cpu,1,5.00,4.00,6.00,90,4.50,5.50,3,%d\n", part[1], q, part[2], q, k->cases);
    }
}

/* DIR/device.txt (case set CASES, IDS) and DIR/vkcost.csv without SKIP_CMD's and SKIP_VAR's cases, plus EXTRA rows */
static int fake_folder(const char *dir, int cases, const char *ids, const char *skip_cmd, const char *skip_var,
                       const char *extra)
{
    char path[512];
    snprintf(path, sizeof path, "%s/device.txt", dir);
    FILE *f = fopen(path, "w");
    if (!f)
        return 0;
    fprintf(f, "vkcost: version 2, cases %d (fingerprint 7ccf5a95d58d91a6)\nmeasured: 2026-12-05T19:20:10Z\n"
               "device: AMD Radeon RX 6700 XT (RADV NAVI22)\nids: %s\n"
               "driver: radv Mesa 26.2.6 (driverVersion 0x06802006)\ndriver-id: radv (VkDriverId 3)\n", cases, ids);
    fclose(f);
    snprintf(path, sizeof path, "%s/vkcost.csv", dir);
    Fake k = {fopen(path, "w"), skip_cmd, skip_var, cases};
    if (!k.f)
        return 0;
    fprintf(k.f, "command,variant,size,pipeline,metric,n,median_ns,p5_ns,p95_ns,runs,run_lo_ns,run_hi_ns,nruns,cases\n");
    case_set_fingerprint(fake_row, &k);
    fputs(extra, k.f);
    fclose(k.f);
    return 1;
}

/* the code's cases with every optional feature on, as missing_on_device() sees them on such a device: how many the
 * folder lacks, and their variants joined by "; " into WHAT */
static int lacked(char *what, size_t n)
{
    int c = 0;
    size_t o = 0;
    has_eds3_blend = has_eds3_mask = has_pushdesc = has_descbuf = 1;
    ncases = 0;
    build_cases();
    what[0] = 0;
    for (int i = 0; i < ncases; i++)
        if (!cases[i].hidden && only_gpu(&cases[i]) && missing_case(cases[i].cmd, cases[i].var, cases[i].pipe, 0)) {
            c++;
            if (o < n)
                o += (size_t)snprintf(what + o, n - o, "%s%s | %s", o ? "; " : "", cases[i].cmd, cases[i].var);
        }
    return c;
}

static void check_missing(const char *dir)
{
    static const char ids[] = "vendorID 0x1002, deviceID 0x73df, revision 0xc5, discrete";
    char got[2048], want[2048];
    VkcOptions o = {VKC_RUNS_DEFAULT, VKC_NMAX, NULL, 0, 0, NULL, dir};

    /* the CSV and device.txt readers */
    char line[] = "\"a \"\"b\"\", c\",d,,\"e\"", *f[8];
    int nf = csv_fields(line, f, 8);
    snprintf(got, sizeof got, "%d [%s] [%s] [%s] [%s]", nf, f[0], nf > 1 ? f[1] : "", nf > 2 ? f[2] : "",
             nf > 3 ? f[3] : "");
    check("csv_fields: a quoted field with a comma and a doubled quote, an empty one", !strcmp(got,
          "4 [a \"b\", c] [d] [] [e]"), got);
    int c1 = -1, c2 = -1, c3 = -1;
    int r = cases_of("version 3, cases 2 (fingerprint 6ff8ed89c8539916)", &c1) &&
            cases_of("cases 1 (added: the runs predate the vkcost: line)", &c2) && !cases_of("version 3", &c3);
    snprintf(got, sizeof got, "%d %d", c1, c2);
    check("cases_of: version 3, cases 2 -> 2; cases 1 (added: ...) -> 1; version 3 -> none", r && c1 == 2 && c2 == 1,
          got);

    /* a folder of case set 1 lacks the pair dispatch+barrier, and keeps a row of a case the code no longer has */
    if (!fake_folder(dir, 1, "vendorID 0x1002, deviceID 0x73df, revision 0xc5, discrete (added: sysfs)",
                     "pair dispatch+barrier", NULL,
                     "\"vkCmdGone\",\"a case of before\",0,\"\",gpu,1,1.00,1.00,1.00,90,1.00,1.00,3,1\n")) {
        check("the folder written", 0, dir);
        return;
    }
    r = missing_read(&o);
    check("a folder of case set 1 is read", r && miss.cases == 1 && miss.total == 403, "");
    int n = lacked(got, sizeof got);
    snprintf(want, sizeof want, "pair dispatch+barrier | dispatch 1 groups of 64; barrier compute->compute; "
                                "pair dispatch+barrier | dispatch 16 groups of 64; barrier compute->compute; "
                                "pair dispatch+barrier | dispatch 64 groups of 64; barrier compute->compute; "
                                "pair dispatch+barrier | dispatch 1024 groups of 64; barrier compute->compute");
    check("it lacks exactly the pair's 4 cases, no CPU case", n == 4 && !miss.cpu_run && !strcmp(got, want), got);
    VkcKey *gone = NULL;
    for (int i = 0; i < miss.nkey; i++)
        if (!strcmp(miss.key[i].cmd, "vkCmdGone"))
            gone = &miss.key[i];
    check("its row of a case the code dropped is listed, not matched", gone && !gone->matched, "");
    snprintf(now_ids, sizeof now_ids, "%s", ids);
    snprintf(now_driver, sizeof now_driver, "radv Mesa 26.2.6 (driverVersion 0x06802006)");
    now_lib[0] = 0;
    check("its ids: line, its added note cut, is this device's; the driver too; 4 cases to run",
          missing_on_device() && miss.gpu_run == 4 && miss.cpu_run == 0, miss.ids);
    snprintf(now_driver, sizeof now_driver, "radv Mesa 26.3.0 (driverVersion 0x06803000)");
    check("another driver: line refused", !missing_on_device(), now_driver);
    snprintf(now_driver, sizeof now_driver, "radv Mesa 26.2.6 (driverVersion 0x06802006)");
    snprintf(now_lib, sizeof now_lib, "/x/vulkan.so (sha256 %064d, ICD interface 5)", 0);
    check("a driver library where the folder's runs had none refused", !missing_on_device(), now_lib);
    now_lib[0] = 0;

    /* --only: the cases both lack and match */
    o.only = "16 groups";
    r = missing_read(&o);
    n = lacked(got, sizeof got);
    check("with --only 16 groups, one of them", r && n == 1 && strstr(got, "dispatch 16 groups"), got);
    o.only = NULL;

    /* a folder of the code's own case set that lacks one CPU case (a run stopped early) */
    fake_folder(dir, 2, ids, NULL, "1 command buffer empty, timeline signal", "");
    r = missing_read(&o);
    n = lacked(got, sizeof got);
    snprintf(got + strlen(got), sizeof got - strlen(got), " (%d GPU, %d CPU)", n, miss.cpu_run);
    check("a folder of case set 2 lacking a CPU case: that case alone", r && n == 0 && miss.cpu_run == 1, got);

    /* refused: a newer case set, one it cannot complete, nothing lacked */
    fake_folder(dir, 3, ids, NULL, NULL, "");
    check("case set 3 refused", !missing_read(&o), "");
    fake_folder(dir, 0, ids, NULL, NULL, "");
    check("case set 0 refused", !missing_read(&o), "");
    fake_folder(dir, 1, ids, NULL, NULL, "");
    check("a folder of case set 1 that lacks nothing refused", !missing_read(&o), "");
    ncases = 0;
    snprintf(got, sizeof got, "%s/device.txt", dir);
    remove(got);
    snprintf(got, sizeof got, "%s/vkcost.csv", dir);
    remove(got);
    remove(dir);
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

    snprintf(path, sizeof path, "%s/vkcost-units-missing", dir);
#ifdef _WIN32
    _mkdir(path);
#else
    mkdir(path, 0777);
#endif
    check_missing(path);
    return failed;
}
