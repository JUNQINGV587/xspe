# SPDX-License-Identifier: GPL-3.0-or-later
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/grammar.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/kinds.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/insts.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/glsl450.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/int.lisp
    ${CMAKE_CURRENT_LIST_DIR}/flt.lisp
    ${CMAKE_CURRENT_LIST_DIR}/comp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ext450.lisp
    ${CMAKE_CURRENT_LIST_DIR}/emit.lisp)
