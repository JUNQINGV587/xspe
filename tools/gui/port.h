/* SPDX-License-Identifier: GPL-3.0-or-later
   port.h: the system's names beside C99's, included first. The GUI uses POSIX.1-2008 and the counts of the CPUs
   and of the memory (sysconf), which the BSDs give by default and glibc with _GNU_SOURCE. */
#ifndef GUI_PORT_H
#define GUI_PORT_H
#if defined(__linux__)
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#elif !defined(__FreeBSD__) && !defined(__NetBSD__) && !defined(__OpenBSD__) && !defined(__DragonFly__) && \
	!defined(__APPLE__)
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE 700
#endif
#endif
#endif
