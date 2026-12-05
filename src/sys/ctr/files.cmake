# SPDX-License-Identifier: GPL-3.0-or-later
# The 3DS machine (README.md), in load order: the memory map, FCRAM's pages, the loader, the CPU's run loop and
# its hooks, the process's start, the PICA200 (its registers, the GX commands, the LCDs, and its triangles through
# the presenter: gpuvk.lisp, after src/isel/picavk.lisp), the Y2R engine (y2r.lisp). The kernel and the services
# are their own area (kernel/files.cmake); the entry (main.lisp) is XSPE_MACHINE_MAIN.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/params.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/blz.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/ncch.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/cia.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/boot.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpulcd.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpuvk.lisp
    ${CMAKE_CURRENT_LIST_DIR}/y2r.lisp)
