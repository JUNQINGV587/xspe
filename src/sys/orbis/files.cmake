# SPDX-License-Identifier: GPL-3.0-or-later
# The Orbis OS family (the PS4 and the PS5), in load order: what both
# machines share. The machine's parameters (XSPE_ORBIS_PARAMS, its
# machine.cmake) come right after the package.
if(NOT XSPE_ORBIS_PARAMS)
    message(FATAL_ERROR "src/sys/orbis: the machine sets no XSPE_ORBIS_PARAMS")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${XSPE_ORBIS_PARAMS}
    ${CMAKE_CURRENT_LIST_DIR}/nid.lisp
    ${CMAKE_CURRENT_LIST_DIR}/self.lisp
    ${CMAKE_CURRENT_LIST_DIR}/module.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cpu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/display.lisp
    ${CMAKE_CURRENT_LIST_DIR}/boot.lisp)
