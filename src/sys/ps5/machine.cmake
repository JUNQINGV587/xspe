# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation 5 (a stub, src/sys/ps5/README.md): its CPU is x86-64
# (src/isa/x86 as a guest, interpreted as the PS4's), its GPU's shader ISA
# RDNA (src/isa/rdna, encodings only). The executable loader and the
# kernel's HLE are the Orbis ones the PS4 and the PS5 share (src/sys/orbis,
# loaded first, XSPE_MACHINE_BASE), with the PS5's differences here. No
# recompiler and no isel pair yet: the guests run in their interpreters.
set(XSPE_GUESTS x86 rdna)
set(XSPE_MACHINE_INTERP ON)
# the Orbis family's shared area, before the machine's own files; its
# build-time parameters for this machine (SELF magic, address layout)
set(XSPE_MACHINE_BASE sys/orbis)
set(XSPE_ORBIS_PARAMS ${CMAKE_CURRENT_LIST_DIR}/params.lisp)
set(XSPE_MACHINE_AREAS)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
