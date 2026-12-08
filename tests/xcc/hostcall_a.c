/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Calls of functions no file defines: with --native, each is hcall K of the
 * image's host table, its name and signature listed (hostcall.cmake) */
int host_put(const char *s, int n);
double host_sqrt(double x);
void host_note(void);

int
main(void)
{
	host_note();
	return host_put("hi", 2) + (int)host_sqrt(4.0);
}
