# SPDX-License-Identifier: GPL-3.0-or-later
# The GBA's HLE BIOS (src/sys/gba/machine.cmake's XSPE_MACHINE_HLE_AREAS): the interrupt's entry and return and the
# software interrupts, at the BIOS's addresses. The machine (src/sys/gba) calls its hooks (bios-call, bios-reset,
# bios-say-summary, sched.lisp), which without it say that no BIOS is there.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/calls.lisp
    ${CMAKE_CURRENT_LIST_DIR}/bios.lisp)
