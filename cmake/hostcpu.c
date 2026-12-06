/* SPDX-License-Identifier: GPL-3.0-or-later
 * hostcpu.c - the building CPU's x86-64 features, for cmake/hostcpu.cmake.
 *
 * Prints one line per fact: "vendor <name>", "family <n>", "model <n>",
 * then "feature <name>" for each feature the CPU has and the OS enables,
 * named as the x86 forms' (:cpuid ...) keywords (src/isa/x86/gen/*.lisp).
 * CPUID leaves and bits: [SDM] (docs/refs.md; Vol. 2, 325383-093US), the
 * CPUID page's feature tables. The OS saves the vector state when XCR0[2:1]
 * = 11b (read with XGETBV): VEX instructions raise #UD otherwise ([SDM],
 * chapter 2, the VEX exception tables); the AVX-512 state (the opmasks and
 * the upper ZMM halves and registers) when XCR0[7:5] = 111b too, without
 * which EVEX instructions raise #UD ([SDM] Vol. 2A, 2.7.11.1, Table 2-39:
 * 111xx111b).
 */
#include <stdio.h>
#include <string.h>
#if defined(__x86_64__) || defined(__i386__)
#include <cpuid.h>

static void cpuid(unsigned leaf, unsigned sub, unsigned r[4])
{
    __cpuid_count(leaf, sub, r[0], r[1], r[2], r[3]);
}

static unsigned long long xgetbv0(void)
{
    unsigned lo, hi;
    __asm__ volatile(".byte 0x0f, 0x01, 0xd0" : "=a"(lo), "=d"(hi) : "c"(0));
    return ((unsigned long long)hi << 32) | lo;
}

#define BIT(r, n) (((r) >> (n)) & 1u)

int main(void)
{
    unsigned r[4], max, maxx, l1[4], l7[4] = {0}, l71[4] = {0}, x1[4] = {0};
    char vendor[13];
    unsigned fam, model;
    int ymm = 0, zmm = 0;

    cpuid(0, 0, r);
    max = r[0];
    memcpy(vendor, &r[1], 4);
    memcpy(vendor + 4, &r[3], 4);
    memcpy(vendor + 8, &r[2], 4);
    vendor[12] = 0;
    cpuid(1, 0, l1);
    if (max >= 7) {
        cpuid(7, 0, l7);
        if (l7[0] >= 1) cpuid(7, 1, l71);
    }
    cpuid(0x80000000u, 0, r);
    maxx = r[0];
    if (maxx >= 0x80000001u) cpuid(0x80000001u, 0, x1);

    /* family and model with their extended fields (Vol. 2A, CPUID, Figure 3-6) */
    fam = (l1[0] >> 8) & 15;
    model = (l1[0] >> 4) & 15;
    if (fam == 15) fam += (l1[0] >> 20) & 255;
    if (fam == 6 || fam >= 15) model |= ((l1[0] >> 16) & 15) << 4;
    printf("vendor %s\nfamily %u\nmodel %u\n", vendor, fam, model);

    /* OSXSAVE and XCR0[2:1] = 11b: the OS saves the xmm and ymm state */
    if (BIT(l1[2], 27)) ymm = (xgetbv0() & 6) == 6, zmm = ymm && (xgetbv0() & 0xE0) == 0xE0;

#define F(cond, name) do { if (cond) printf("feature %s\n", name); } while (0)
    /* leaf 1, EDX and ECX */
    F(BIT(l1[3], 25), "sse");
    F(BIT(l1[3], 26), "sse2");
    F(BIT(l1[2], 0), "sse3");
    F(BIT(l1[2], 1), "pclmulqdq");
    F(BIT(l1[2], 9), "ssse3");
    F(BIT(l1[2], 12) && ymm, "fma");
    F(BIT(l1[2], 19), "sse4-1");
    F(BIT(l1[2], 20), "sse4-2");
    F(BIT(l1[2], 22), "movbe");
    F(BIT(l1[2], 23), "popcnt");
    F(BIT(l1[2], 25), "aes");
    F(BIT(l1[2], 26), "xsave");
    F(BIT(l1[2], 28) && ymm, "avx");
    F(BIT(l1[2], 29) && ymm, "f16c");
    F(BIT(l1[2], 30), "rdrand");
    /* leaf 7, sub-leaf 0: EBX, ECX, EDX */
    F(BIT(l7[1], 3), "bmi1");
    F(BIT(l7[1], 4), "hle");
    F(BIT(l7[1], 5) && ymm, "avx2");
    F(BIT(l7[1], 8), "bmi2");
    F(BIT(l7[1], 16) && zmm, "avx512f");
    F(BIT(l7[1], 17) && zmm, "avx512dq");
    F(BIT(l7[1], 28) && zmm, "avx512cd");
    F(BIT(l7[1], 30) && zmm, "avx512bw");
    F(BIT(l7[1], 31) && zmm, "avx512vl");
    F(BIT(l7[2], 1) && zmm, "avx512vbmi");
    F(BIT(l7[2], 12) && zmm, "avx512bitalg");
    F(BIT(l7[2], 6) && zmm, "avx512vbmi2");
    F(BIT(l7[2], 14) && zmm, "avx512vpopcntdq");
    F(BIT(l7[1], 11), "rtm");
    F(BIT(l7[1], 18), "rdseed");
    F(BIT(l7[1], 19), "adx");
    F(BIT(l7[1], 24), "clwb");
    F(BIT(l7[1], 29), "sha");
    F(BIT(l7[2], 8), "gfni");
    F(BIT(l7[2], 9) && ymm, "vaes");
    F(BIT(l7[2], 22), "rdpid");
    F(BIT(l7[2], 25), "cldemote");
    F(BIT(l7[2], 27), "movdiri");
    F(BIT(l7[3], 14), "serialize");
    /* leaf 7, sub-leaf 1: EAX, EDX */
    F(BIT(l71[0], 4) && ymm, "avx-vnni");
    F(BIT(l71[0], 23) && ymm, "avx-ifma");
    F(BIT(l71[3], 4) && ymm, "avx-vnni-int8");
    F(BIT(l71[3], 10) && ymm, "avx-vnni-int16");
    /* leaf 80000001H, ECX: LZCNT (ABM), PREFETCHW */
    F(BIT(x1[2], 5), "lzcnt");
    F(BIT(x1[2], 8), "prefetchw");
#undef F
    return 0;
}
#else
int main(void)
{
    printf("vendor none\nfamily 0\nmodel 0\n");
    return 0;
}
#endif
