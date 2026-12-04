# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo Game Boy Color: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=gbc (Nintendo Game Boy Color) is a skeleton, not buildable yet "
    "(the CPU's ISA is not in xspe). First missing: The Game Boy first (`src/sys/gb`, a skeleton); the Color as a machine on it (`XSPE_MACHINE_BASE sys/gb`, as the PS5 on `sys/orbis`). "
    "See src/sys/gbc/README.md.")
