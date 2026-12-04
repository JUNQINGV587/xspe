# SPDX-License-Identifier: GPL-3.0-or-later
# Fujitsu FM Towns Marty: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=towns (Fujitsu FM Towns Marty) is a skeleton, not buildable yet "
    "(the ISA is in xspe, this CPU's model is not). First missing: The x86's system level in `src/isa/i386`. "
    "See src/sys/towns/README.md.")
