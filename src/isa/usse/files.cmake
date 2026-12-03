# SPDX-License-Identifier: GPL-3.0-or-later
# The SGX543's USSE (the PS Vita's GPU shaders): the state, the operand model, the encodings from ScarletNX's
# usse.decode written as committed Lisp, the semantics, the guest role, the assembler and GXP programs (README.md).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ops.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defusse.lisp
    ${CMAKE_CURRENT_LIST_DIR}/semf.lisp
    ${CMAKE_CURRENT_LIST_DIR}/semd.lisp
    ${CMAKE_CURRENT_LIST_DIR}/semi.lisp
    ${CMAKE_CURRENT_LIST_DIR}/semt.lisp
    ${CMAKE_CURRENT_LIST_DIR}/semm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/exec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/asm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gxp.lisp)
