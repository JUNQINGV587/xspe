# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation Portable (README.md): its CPU is the Allegrex (src/isa/mips, model allegrex, with its FPU
# and VFPU), interpreted, every access through the PSP's memory map (bus.lisp: the kernel and uncached
# address bits dropped, scratchpad, VRAM and RAM, anything else a bus error). The machine's own area
# (src/sys/psp: the map, the loader of ELF and PRX programs and of EBOOT.PBP, the CPU's run loop and its
# threads) calls the kernel's and the libraries' HLE by NID (sys/psp/hle, an HLE area).
set(XSPE_GUESTS mips)
set(XSPE_MIPS_MODELS allegrex)
set(XSPE_MACHINE_CPU allegrex)
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MIPS_BUS ON)
set(XSPE_MACHINE_MODES hle)
set(XSPE_MACHINE_AREAS sys/psp/hle)
set(XSPE_MACHINE_HLE_AREAS sys/psp/hle)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
