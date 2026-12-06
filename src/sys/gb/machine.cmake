# SPDX-License-Identifier: GPL-3.0-or-later
# Nintendo Game Boy (src/sys/gb/README.md): the SM83 (src/isa/sm83) and the hardware around it, the PPU, the APU,
# the timer, the buttons, the serial port, the cartridge's controllers (files.cmake). Every bus access of the SM83 is
# one M-cycle, where the machine moves its devices (bus.lisp, mem.lisp).
#
# The machine has no firmware the games call: its boot ROM only starts them, and the machine starts where it would
# leave them (or runs one, --boot-rom). hle, mle and lle are therefore the same machine: the three modes are listed
# with no area to add or leave out in any of them.
#
# The SM83 runs in its interpreter (the interp switch: no SM83 -> x86-64 recompiler yet).
set(XSPE_GUESTS sm83)
set(XSPE_MACHINE_MODES hle mle lle)
set(XSPE_MACHINE_CPU sm83)
set(XSPE_MACHINE_INTERP ON)
# the four sound channels, the GBA's too (src/dev/psg)
set(XSPE_MACHINE_BASE dev/psg)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/show.lisp ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
