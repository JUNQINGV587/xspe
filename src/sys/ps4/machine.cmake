# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation 4: the APU's Jaguar cores (x86-64, src/isa/x86 as a
# guest), its GCN GPU (Liverpool, gfx7: src/isa/gcn); the Orbis OS's loader and kernel
# HLE shared with the PS5 (src/sys/orbis), the PS4's own libraries
# (src/sys/ps4). The binary interprets the CPU (no x86 -> x86 pair yet) and
# never jumps into guest code (src/sys/ps4/README.md).
set(XSPE_GUESTS x86 gcn)
set(XSPE_MACHINE_INTERP ON)
# the Orbis family's shared area, before the machine's own files; its
# build-time parameters for this machine (SELF version, address layout)
set(XSPE_MACHINE_BASE sys/orbis)
set(XSPE_ORBIS_PARAMS ${CMAKE_CURRENT_LIST_DIR}/params.lisp)
set(XSPE_MACHINE_AREAS)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
