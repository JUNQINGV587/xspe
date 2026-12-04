# SPDX-License-Identifier: GPL-3.0-or-later
# Atari ST: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=st (Atari ST) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The memory map (ROM at 0xFC0000 or 0xE00000), the bus errors of unmapped addresses. "
    "See src/sys/st/README.md.")
