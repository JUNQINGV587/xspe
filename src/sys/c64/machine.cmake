# SPDX-License-Identifier: GPL-3.0-or-later
# Commodore 64: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=c64 (Commodore 64) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The memory map and its banking (the 6510's port, the PLA). "
    "See src/sys/c64/README.md.")
