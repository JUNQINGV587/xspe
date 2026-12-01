# SPDX-License-Identifier: GPL-3.0-or-later
# The PS4's HLE: its own libraries (VideoOut, Gnm), then the dispatch of
# every HLE function (the last file).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/videoout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gnm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dispatch.lisp)
