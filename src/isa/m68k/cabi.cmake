# SPDX-License-Identifier: GPL-3.0-or-later
# C compiler target for Motorola 680x0 System V (SVR4).
xspe_cabi_target(m68k-sysv
    ABI m68k-sysv
    DEFISA model/m68000.lisp
    PREDEF __m68k__ 1 __mc68000__ 1)
