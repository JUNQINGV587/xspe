# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation 2: the Emotion Engine's R5900 core (MIPS, model r5900),
# its vector units (src/isa/vu), the GS (src/isa/gs); the EE kernel and the
# IOP's modules as HLE (src/sys/ps2/README.md). The binary interprets the
# guests: there is no MIPS -> x86-64 recompiler yet.
set(LPS3_GUESTS mips gs vu)
set(LPS3_MACHINE_INTERP ON)
set(LPS3_MACHINE_AREAS)
# the EE's loads, stores and fetches go through the machine's bus
# (src/isa/mips/state.lisp, "A machine's bus"): this file, before the ISAs
list(APPEND LPS3_LISP ${CMAKE_CURRENT_LIST_DIR}/bus0.lisp)
# the entry of the emulator binary
set(LPS3_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
