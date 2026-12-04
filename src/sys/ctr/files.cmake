# SPDX-License-Identifier: GPL-3.0-or-later
# The 3DS machine (README.md), in load order: the memory map, FCRAM's pages, the loader, the CPU's run loop and
# its hooks, the process's start, the stand-ins of the PICA200's functions. The kernel and the services are their
# own area (kernel/files.cmake); the entry (main.lisp) is XSPE_MACHINE_MAIN.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/params.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/blz.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/ncch.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/cia.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/boot.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpustub.lisp)
