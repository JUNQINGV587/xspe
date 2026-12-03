# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita machine (README.md), in load order: the memory map, the NID table (generated at build time from
# ScarletNX's .hook specs, cmake/vita.cmake), the loader, the CPU's run loop and its hooks, the display. The HLE is its
# own area (hle/files.cmake); the entry (main.lisp) is XSPE_MACHINE_MAIN.
if(NOT XSPE_VITA_NID_LISP)
    message(FATAL_ERROR "src/sys/vita: no NID table (XSPE_VITA_NID_LISP: -DXSPE_SCARLETNX_DIR=<a ScarletNX checkout>)")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/params.lisp
    ${CMAKE_CURRENT_LIST_DIR}/nidtab.lisp
    ${XSPE_VITA_NID_LISP}
    ${CMAKE_CURRENT_LIST_DIR}/nidmore.lisp
    ${CMAKE_CURRENT_LIST_DIR}/nidname.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/self.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/reloc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/module.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/loader/boot.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/display.lisp)
