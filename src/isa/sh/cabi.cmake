# SPDX-License-Identifier: GPL-3.0-or-later
# C compiler target for SuperH ELF (little-endian SH-4).
xspe_cabi_target(sh-elf
    ABI sh-elf
    DEFISA model/sh4.lisp
    PREDEF __sh__ 1 __SH4__ 1)
