# SPDX-License-Identifier: GPL-3.0-or-later
# Sega Saturn: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=saturn (Sega Saturn) is a skeleton, not buildable yet "
    "(the CPU is in xspe). First missing: The memory map of both SH-2s (the cache-through mirrors), the SH7604's on-chip devices (DMA, the division unit, FRT, WDT). "
    "See src/sys/saturn/README.md.")
