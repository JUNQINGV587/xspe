/* SPDX-License-Identifier: GPL-3.0-or-later */
/* tools/xcc parses this, and refuses to lower it: the bitcode has no long double */
int
ok(int a)
{
	return a + 1;
}

long double
half(long double v)
{
	return v / 2;
}
