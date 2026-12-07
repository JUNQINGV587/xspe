# SPDX-License-Identifier: GPL-3.0-or-later
# The Flash Player machine (src/sys/flash): SWF loader, AVM1/AVM2 runtime, HLE hooks.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/rt.lisp)
