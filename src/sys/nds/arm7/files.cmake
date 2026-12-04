# SPDX-License-Identifier: GPL-3.0-or-later
# The DS's HLE ARM7 (src/sys/nds/machine.cmake's XSPE_MACHINE_HLE_AREAS): the ARM7's side of the IPC FIFO answered
# without an ARM7: its services (pxi.lisp), its sound driver (sndtab.lisp, seq.lisp: the sequence player; sound.lisp: the commands), the hooks the board calls (hooks.lisp:
# arm7-send, arm7-sync, arm7-line, arm7-tick, arm7-alarm, arm7-reset, arm7-say-summary, declared in sched.lisp),
# which without it leave the ARM9's words unanswered.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/pxi.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sndtab.lisp
    ${CMAKE_CURRENT_LIST_DIR}/seq.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sound.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hooks.lisp)
