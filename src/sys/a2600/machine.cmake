# SPDX-License-Identifier: GPL-3.0-or-later
# Atari 2600: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=a2600 (Atari 2600) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The memory map with its mirrors (13 bits), the RIOT, the TIA (its WSYNC, the object positions, the collisions). "
    "See src/sys/a2600/README.md.")
