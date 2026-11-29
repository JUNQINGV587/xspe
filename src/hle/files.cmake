# SPDX-License-Identifier: GPL-3.0-or-later
# The HLE firmware, in load order; dispatch.lisp must stay last.
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/sha1.lisp
    ${CMAKE_CURRENT_LIST_DIR}/nid.lisp)
