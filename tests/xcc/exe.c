/* SPDX-License-Identifier: GPL-3.0-or-later */
/* a program whose --exe header tests/xcc/exehead.cmake reads: one
 * thread-local object with an initialiser, one without */
_Thread_local int counted = 5;
static _Thread_local long long zeroed;

int
main(void)
{
	return counted + (int)zeroed - 5;
}
