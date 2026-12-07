# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation (PS1): the R3000A (src/isa/mips, model r3000a) and its
# GTE, the GPU (src/isa/psxgpu); the hardware around them
# (src/sys/ps1/files.cmake), the HLE BIOS (sys/ps1/bios). The R3000A runs
# in recompiled blocks on x86-64 by default (src/rec/mips.lisp and
# ps1.lisp, mipsx86m.lisp's map; --interp or the interp switch interprets
# it; IA-32 has no map for it: interpreted), the GPU in its interpreter;
# every CPU access goes through the PS1's memory map (the mips-bus
# switch, src/isa/mips/bus.lisp); the presenter (src/present) draws its
# GPU's primitives and shows its display area (present.lisp).
set(XSPE_GUESTS mips psxgpu)
# the guest whose recompiler runs the R3000A (cmake/switch.cmake, cmake/recpairs.cmake)
set(XSPE_MACHINE_REC mips)
# high-level emulated only: its BIOS is HLE (cmake/switch.cmake)
set(XSPE_MACHINE_MODES hle)
# the main CPU's model, which a window's title names after the machine (cmake/switch.cmake): the R3000A
set(XSPE_MACHINE_CPU r3000a)
# switches: the CPU's accesses through the memory map
set(XSPE_MIPS_BUS ON)
# the root counters, a bank of the shared description (src/dev/rcnt); the
# SPU's voices, a bank of the sound chips' (src/dev/spu)
set(XSPE_MACHINE_BASE dev/rcnt dev/spu)
set(XSPE_MACHINE_AREAS sys/ps1/bios)
set(XSPE_MACHINE_HLE_AREAS sys/ps1/bios)
# the binary only: the picture shown through the presenter, the entry
# the GPU hosts it is described for: Vulkan, the Voodoo (its pictures and draws through
# the presenter's planner, src/present/vd*.lisp), and the Vita's SGX (src/present/sg*.lisp),
# and the 3DS's PICA200 (src/present/pc*.lisp)
set(XSPE_MACHINE_GPUS vk mtl dx12 voodoo sgx pica)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/show.lisp ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
