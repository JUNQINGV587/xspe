/* SPDX-License-Identifier: GPL-3.0-or-later
   build.h: a kit built without the cmake binary (README.md, "How a kit is built without CMake"). */
#ifndef GUI_BUILD_H
#define GUI_BUILD_H

typedef struct {
	const char *src;       /* the source tree */
	const char *out;       /* the build folder */
	const char *machine;   /* src/sys/<machine> */
	const char *mode;      /* hle, mle, lle, or NULL for the machine's first */
	const char *vk_limits; /* spec or device */
	const char *self;      /* this program, which is also the build's `cmake -P` and `cmake -E` */
	int jobs;
	int configure_only;    /* stop after the CMake files ran: print the kit's Lisp files */
	const char **defs;     /* NAME=VALUE cache entries after the GUI's own (-D), NULL-terminated, or NULL */
} BuildOpts;

/* configure and build the kit; the commands and their output go to stdout and stderr. 0 when the kit is made */
int kit_build(const BuildOpts *o);

#endif
