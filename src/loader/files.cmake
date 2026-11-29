# SPDX-License-Identifier: GPL-3.0-or-later
# The loader, in load order.
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hosts.lisp
    ${CMAKE_CURRENT_LIST_DIR}/util.lisp
    ${CMAKE_CURRENT_LIST_DIR}/aes.lisp
    ${CMAKE_CURRENT_LIST_DIR}/inflate.lisp
    ${CMAKE_CURRENT_LIST_DIR}/keys.lisp
    ${CMAKE_CURRENT_LIST_DIR}/self.lisp
    ${CMAKE_CURRENT_LIST_DIR}/elf.lisp
    ${CMAKE_CURRENT_LIST_DIR}/psf.lisp
    ${CMAKE_CURRENT_LIST_DIR}/iso.lisp
    ${CMAKE_CURRENT_LIST_DIR}/boot.lisp)
