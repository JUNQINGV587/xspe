# SPDX-License-Identifier: GPL-3.0-or-later
# Apple Macintosh Quadra 800: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=quadra800 (Apple Macintosh Quadra 800) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The 68040's MMU and its FPU's coverage in `src/isa/m68k` (to check). "
    "See src/sys/quadra800/README.md.")
