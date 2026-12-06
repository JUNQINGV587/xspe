# SPDX-License-Identifier: GPL-3.0-or-later
# The SM83 (the Game Boy's CPU), package ISA.SM83: its opcode table from gbdev's (gen/, tools/sm83gen,
# facts only), the semantics by mnemonic, the bus a machine defines again, the guest role.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/bus.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defsm83.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/opcodes.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/exec.lisp)
