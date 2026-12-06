# SPDX-License-Identifier: GPL-3.0-or-later
# The NES (src/sys/nes/README.md): the 2A03's core is src/isa/m6502's rp2a03 on the machine's bus, every cycle a
# call (XSPE_M6502_BUS, as the Atari 2600's 6507), run by its interpreter. It has no firmware the games call, so
# hle, mle and lle are the same machine.
set(XSPE_GUESTS m6502)
set(XSPE_M6502_MODELS rp2a03)
set(XSPE_MACHINE_MODES hle mle lle)
set(XSPE_MACHINE_INTERP ON)
set(XSPE_M6502_BUS ON)
# the main CPU's model, which a window's title names after the machine (cmake/switch.cmake)
set(XSPE_MACHINE_CPU rp2a03)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/show.lisp ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
