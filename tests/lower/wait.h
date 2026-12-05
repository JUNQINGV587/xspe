/* wait.h - tests/lower/wait.lisp's test clock, declared before the generated C (force-included: it includes
 * nothing) */
/* SPDX-License-Identifier: GPL-3.0-or-later */
#define WAIT_TEST_CAT_(a, b) a##_##b
#define WAIT_TEST_CAT(a, b) WAIT_TEST_CAT_(a, b)
unsigned long long WAIT_TEST_CAT(CTIL_PREFIX, host_wt_clock)(void);
void WAIT_TEST_CAT(CTIL_PREFIX, host_wt_work)(void);
void WAIT_TEST_CAT(CTIL_PREFIX, host_wt_other)(void);
