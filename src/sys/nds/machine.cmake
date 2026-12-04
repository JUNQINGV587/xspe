# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo DS: a skeleton (README.md), future planning work. Nothing of the machine
# is written yet, so a build of it stops here and names what is missing first. Replace
# this file with the machine's own when its first area exists (src/sys/ps5/machine.cmake
# is a small one to follow). tests/sys/skeleton.cmake checks that it stops.
message(FATAL_ERROR "XSPE_MACHINE=nds (Nintendo DS) is a skeleton, not buildable yet "
    "(the ISA is in xspe, this CPU's model is not). First missing: ARMv4T and ARMv5TE models of `src/isa/a32` (no Thumb-2, no ARMv6 media instructions; ARMv5TE adds CLZ, BLX, QADD..., LDRD/STRD, the DSP multiplies). "
    "See src/sys/nds/README.md.")
