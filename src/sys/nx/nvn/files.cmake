# SPDX-License-Identifier: GPL-3.0-or-later
# The NVN hooks' layer in hle (src/sys/nx/nvn/README.md), in load order:
# included in XSPE_MACHINE_HLE_AREAS on the Switch (src/sys/nx/machine.cmake).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
    ${CMAKE_CURRENT_LIST_DIR}/bank.lisp
    ${CMAKE_CURRENT_LIST_DIR}/device.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/queue.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmdbuf.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/prog.lisp
    ${CMAKE_CURRENT_LIST_DIR}/draw.lisp
    ${CMAKE_CURRENT_LIST_DIR}/copy.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sync.lisp
    ${CMAKE_CURRENT_LIST_DIR}/stateget.lisp
    ${CMAKE_CURRENT_LIST_DIR}/debug.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmdbind.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmdstate.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmdwork.lisp
    ${CMAKE_CURRENT_LIST_DIR}/devext.lisp
    ${CMAKE_CURRENT_LIST_DIR}/stateext.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dlss.lisp
    ${CMAKE_CURRENT_LIST_DIR}/window.lisp
    ${CMAKE_CURRENT_LIST_DIR}/texture.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sampler.lisp
    ${CMAKE_CURRENT_LIST_DIR}/pool.lisp
    ${CMAKE_CURRENT_LIST_DIR}/progqueue.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hooks.lisp)
