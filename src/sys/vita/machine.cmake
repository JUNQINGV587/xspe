# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation Vita (README.md): its CPU is a Cortex-A9 running A32, T32 and T16 (src/isa/a32 as a guest,
# interpreted: no A32 -> x86-64 pair yet). The machine's own area (src/sys/vita: the memory map, the loader of
# SELF and SCE ELF modules, the CPU's run loop, the display) has no family to share with; its HLE (the OS's
# libraries by NID, the kernel's threads, files, the system's services) is an area of its own, sys/vita/hle: an HLE
# area (docs/design.md, "Build switches"), in the build with the hle switch on (XSPE_MODE=hle, the default).
# XSPE_MODE=lle leaves it out: the machine loads the game and runs it raw, every import of the system unresolved.
set(XSPE_GUESTS a32)
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MACHINE_MODES hle lle)
set(XSPE_MACHINE_AREAS sys/vita/hle)
set(XSPE_MACHINE_HLE_AREAS sys/vita/hle)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
