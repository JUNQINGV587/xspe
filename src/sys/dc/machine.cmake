# SPDX-License-Identifier: GPL-3.0-or-later
# Sega Dreamcast: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=dc (Sega Dreamcast) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The memory map (the SH-4's P0-P4 areas), the store queues, the SH-4's on-chip devices. "
    "See src/sys/dc/README.md.")
