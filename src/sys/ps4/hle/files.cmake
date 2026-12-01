# SPDX-License-Identifier: GPL-3.0-or-later
# The PS4's HLE: its own libraries, then the dispatch of
# every HLE function (the last file).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/dispatch.lisp)
