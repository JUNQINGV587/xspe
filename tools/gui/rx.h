/* SPDX-License-Identifier: GPL-3.0-or-later
   rx.h: CMake's regular expressions for the GUI's reader of CMake (cmk.c). */
#ifndef GUI_RX_H
#define GUI_RX_H

typedef struct Rx Rx;

/* a group's place in the subject: -1 when it took no part */
typedef struct {
	long so, eo;
} RxMatch;

/* PAT compiled, or NULL with the reason in err */
Rx *rx_compile(const char *pat, char *err, unsigned long errsize);
void rx_free(Rx *r);
/* the first match of R in S, its groups 0 to 9 in g (g may be NULL); notbol: S is not where the subject starts,
   so ^ does not match at it. 1 on a match */
int rx_exec(const Rx *r, const char *s, RxMatch *g, int notbol);

#endif
