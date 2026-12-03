# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's GPU as the SceGxm interface drives it (README.md): programs (GXP), formats, layouts, texture
# control words, the state, its derivation into the abstract graphics state.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gxp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/layout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/texture.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/derive.lisp)
