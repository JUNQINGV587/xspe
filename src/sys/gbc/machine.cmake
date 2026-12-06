# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo Game Boy Color: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=gbc (Nintendo Game Boy Color) is a skeleton, not buildable yet "
    "(its CPU, the SM83, and the Game Boy are in xspe). First missing: the Color as a machine on the Game Boy (`XSPE_MACHINE_BASE sys/gb`, as the PS5 on `sys/orbis`). "
    "See src/sys/gbc/README.md.")
