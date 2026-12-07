/* SPDX-License-Identifier: GPL-3.0-or-later */
/* xcc's strtod and strtof (tools/xcc/libc/strtod.c) against the host's: the
 * bits of each value and where the scan stopped, for numbers at the edges of
 * rounding (halfway cases, subnormals, the largest values, long digit
 * strings, hexadecimal ones). Both are correctly rounded, so both give the
 * same bits (driver.c). */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static const char *const cases[] = {
	"0", "-0.0", "1", "0.1", "1e23", "8.98846567431158e307", "2.2250738585072011e-308",
	"2.2250738585072014e-308", "4.9406564584124654e-324", "2.4703282292062327e-324",
	"2.4703282292062328e-324", "1.7976931348623157e308", "1.7976931348623158e308",
	"1.7976931348623159e308", "9007199254740993", "9007199254740995", "16777217", "16777219",
	"3.4028235e38", "3.4028236e38", "1.401298464324817e-45", "7.006492321624085e-46",
	"7.006492321624086e-46", "123.456e-2", "  -42.5xyz", ".5", "5.", "e5", "0x1.8p3", "0x1p-1074",
	"0x1.fffffffffffffp1023", "0X.8P-2", "-inf", "Infinity", "nan", "NaN(abc)", "1e-400", "1e400",
	"0.000000000000000000000000000000000000000000001", "1.00000000000000011102230246251565404236316680908203125",
	"1.00000000000000011102230246251565404236316680908203124",
	"1.00000000000000011102230246251565404236316680908203126",
	"0x", "+.e1", "7.0e-10", "123456789012345678901234567890",
};
#define N (sizeof cases / sizeof cases[0])

const int ncheck = 2 * (int)N;

uint64_t
check(int k)
{
	const char *s = cases[k / 2];
	char *end;

	if (k % 2 == 0) {
		double d = strtod(s, &end);
		uint64_t b;

		memcpy(&b, &d, sizeof b);
		return b;
	} else {
		float f = strtof(s, &end);
		uint32_t b;

		memcpy(&b, &f, sizeof b);
		return (uint64_t)(end - s) << 32 | b;
	}
}
