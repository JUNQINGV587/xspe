/* SPDX-License-Identifier: GPL-3.0-or-later */
/* an attribute that changes how an object is laid out is refused, named */
struct pair {
	char c;
	int x;
} __attribute__((packed));
