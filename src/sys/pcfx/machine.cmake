# SPDX-License-Identifier: GPL-3.0-or-later
# NEC PC-FX: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=pcfx (NEC PC-FX) is a skeleton, not buildable yet "
    "(the CPU's ISA is not in xspe). First missing: The V810 (a new ISA area. "
    "See src/sys/pcfx/README.md.")
