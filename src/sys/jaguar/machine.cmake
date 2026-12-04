# SPDX-License-Identifier: GPL-3.0-or-later
# Atari Jaguar: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=jaguar (Atari Jaguar) is a skeleton, not buildable yet "
    "(the CPU's ISA is not in xspe). First missing: The Jaguar's RISC ISA (Tom's and Jerry's. "
    "See src/sys/jaguar/README.md.")
