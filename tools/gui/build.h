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

/* configure as kit_build does (its messages to stderr), then print the cache entries the CMake files defined
   (cmk.h's CmkOpt) on stdout: FORMAT "lh" as `cmake -LH` prints them (sorted, neither advanced nor INTERNAL nor
   STATIC, "// doc" over "NAME:TYPE=VALUE"), "gui" all of them, a line each, tab-separated: name, type, value,
   default, advanced, file (under the source tree), line, the STRINGS joined by "|", doc; "panel" those lines
   after "@opt\t", then "@opts-end", then for each XSPE_GPU value (its STRINGS and the values the CMake files
   test) "@gpu\tVALUE\tWHY", WHY the error that refuses it or empty, then "@end" (the Config panel's) */
int kit_options(const BuildOpts *o, const char *format);

/* why the GUI's build does not honour cache entry NAME (it sets it itself), or NULL */
const char *kit_unhonoured(const char *name);

#endif
