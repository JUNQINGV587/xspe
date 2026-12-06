# SPDX-License-Identifier: GPL-3.0-or-later
# The PSP's HLE (src/sys/psp/machine.cmake's XSPE_MACHINE_HLE_AREAS): the kernel's and the libraries'
# functions by NID. The loader and the CPU call its hooks (hle-known, hle-call, hle-start, hle-tick,
# hle-say-summary); the last file makes the dispatch.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/hle.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kcore.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sysmem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sema.lisp
    ${CMAKE_CURRENT_LIST_DIR}/eventflag.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mutex.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mbx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/msgpipe.lisp
    ${CMAKE_CURRENT_LIST_DIR}/fpl.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vpl.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tls.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kernel.lisp
    ${CMAKE_CURRENT_LIST_DIR}/last.lisp)
