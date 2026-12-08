# SPDX-License-Identifier: GPL-3.0-or-later
# PM4 (the PS4's Liverpool command processor, gfx7): registers, the machine,
# memory layouts (tiling), the packets and the processor (README.md).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/regs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tile.lisp
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/derive.lisp
    ${CMAKE_CURRENT_LIST_DIR}/packet.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gfx10.lisp
    ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
