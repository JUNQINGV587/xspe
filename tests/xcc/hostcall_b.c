/* SPDX-License-Identifier: GPL-3.0-or-later */
/* host_put declared otherwise than hostcall_a.c does: one host function has
 * one signature, and the second call of it is refused by name (hostcall.cmake) */
long host_put(long n);

int
other(void)
{
	return (int)host_put(1);
}
