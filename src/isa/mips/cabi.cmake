# SPDX-License-Identifier: GPL-3.0-or-later
# C compiler target for little-endian MIPS o32.
xspe_cabi_target(mipsel-o32
    ABI mips-o32
    DEFISA model/r3000a.lisp
    ORDER 3
    PREDEF __mips__ 1 __mips 1 _MIPSEL 1 __MIPSEL__ 1)
