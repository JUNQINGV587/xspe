/* SPDX-License-Identifier: GPL-3.0-or-later
   mach.h: the machines of a source tree, read at run time from src/sys/<machine>/machine.cmake and README.md. */
#ifndef GUI_MACH_H
#define GUI_MACH_H

#include <stddef.h>

#include "cmk.h"

typedef struct {
	char name[32];     /* the folder under src/sys */
	char title[96];    /* README.md's first heading */
	char modes[3][4];  /* XSPE_MACHINE_MODES: hle, mle, lle; the first is the default */
	int nmodes;
	char refused[512]; /* machine.cmake's FATAL_ERROR (a skeleton), or "" */
} MachInfo;

/* the machines of SRC, sorted by name: their count (0: none, or no tree) */
int mach_list(const char *src, MachInfo **out);
/* the text of the Components pane for MACHINE in MODE (NULL: its first); the kit's name into kit */
char *mach_describe(const char *src, const char *machine, const char *mode, char *kit, unsigned long kitsize);

/* the kit's file name after the CMake files ran, kit.<console>.<model>.<mode> in lower case, as cmake/kit.cmake
   names the binary (docs/run.md): the model is XSPE_MACHINE_CPU, else the first model of the first guest's
   XSPE_<ISA>_MODELS, else that guest's name */
void mach_kit_name(Cmk *m, const char *machine, char *out, size_t size);

#endif
