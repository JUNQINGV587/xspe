# SPDX-License-Identifier: GPL-3.0-or-later
# The SGX543's USSE (the PS Vita's GPU shaders): the state, the operand model, the encodings from ScarletNX's
# usse.decode written as committed Lisp, the semantics, the guest role, the assembler and GXP programs, the
# encoder that the host role finds its words with (README.md).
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
    ${CMAKE_CURRENT_LIST_DIR}/gxp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/enc.lisp)
# the SGX543MP4+'s cost model (role :gpu) only where the SGX is the build's GPU host (XSPE_GPU=sgx): a
# build of the Vita on Vulkan keeps its Vulkan GPU's model; XSPE_USSE_COST for the tests
set(XSPE_USSE_COST ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
# the device memory (dev.lisp, the USSE's bus there) likewise; XSPE_USSE_DEV for the tests
set(XSPE_USSE_DEV ${CMAKE_CURRENT_LIST_DIR}/dev.lisp)
if("usse" IN_LIST XSPE_GPU_ISAS)
    list(APPEND XSPE_LISP ${XSPE_USSE_COST} ${XSPE_USSE_DEV})
endif()
