# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo Wii U: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=wiiu (Nintendo Wii U) is a skeleton, not buildable yet "
    "(the ISA is in xspe, this CPU's model is not). First missing: Espresso: a multi-core model of the GameCube's PowerPC 750 work (`src/sys/gc`). "
    "See src/sys/wiiu/README.md.")
