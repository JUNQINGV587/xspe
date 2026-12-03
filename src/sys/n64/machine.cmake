# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 64: the VR4300 (src/isa/mips, model vr4300), the RCP's
# signal processor (the same ISA, model rsp) and display processor
# (src/isa/rdp); the hardware around them (src/sys/n64/files.cmake,
# README.md). Its guests run in their interpreters (the interp switch: no
# MIPS -> x86-64 recompiler yet); every CPU access goes through the N64's
# memory map with a physical address (the mips-bus switch,
# src/isa/mips/bus.lisp); the presenter (src/present) shows the VI's
# picture (present.lisp, show.lisp).
set(XSPE_GUESTS mips rdp)
set(XSPE_MIPS_MODELS vr4300 rsp)
# hle (the default): the boot ROM skipped, the cartridge's IPL3 run from
# DMEM; lle: also what only the boot ROM and test programs see, and --pif
# (src/sys/n64/README.md, "HLE and LLE"). The HLE has no area of its own.
set(XSPE_MACHINE_MODES hle lle)
set(XSPE_MACHINE_AREAS)
# switches: interpreted, the CPU's accesses through the memory map
set(XSPE_MACHINE_INTERP ON)
set(XSPE_MIPS_BUS ON)
# Until the processors are on this branch (branch n64: the vr4300 and rsp
# models, src/isa/rdp), the machine's own files and their tests are built
# with the MIPS models that are there and tests/sys/n64/stub.lisp in place
# of the processors' contract; the binary needs them.
if(NOT EXISTS ${CMAKE_CURRENT_LIST_DIR}/../../isa/mips/model/vr4300.lisp
   OR NOT EXISTS ${CMAKE_CURRENT_LIST_DIR}/../../isa/rdp/files.cmake)
    set(XSPE_GUESTS mips)
    set(XSPE_MIPS_MODELS r3000a)
    set(XSPE_N64_STUB ON)
endif()
# the binary only: the picture shown through the presenter, the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/show.lisp ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
