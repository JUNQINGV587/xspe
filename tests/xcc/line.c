/* SPDX-License-Identifier: GPL-3.0-or-later */
/* __LINE__ written, and out of a macro, where it is the line of the
 * invocation (its first token, in the main file) */
#define HERE __LINE__
#define AT(x) ((x) + __LINE__)

int written = __LINE__;
int here = HERE;


int at = AT(
    1000);
int twice = HERE + HERE;
#line 40
int later = HERE;
#define NAMED 7 "made.lisp"
#line NAMED
int named = __LINE__;
const char file[] = __FILE__;
# 100 "marker.c" 2
int marked = __LINE__;
const char marker[] = __FILE__;
