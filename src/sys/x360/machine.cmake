# SPDX-License-Identifier: GPL-3.0-or-later
# Microsoft Xbox 360: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=x360 (Microsoft Xbox 360) is a skeleton, not buildable yet "
    "(the ISA is in xspe, this CPU's model is not). First missing: A Xenon model of `src/isa/ppc`. "
    "See src/sys/x360/README.md.")
