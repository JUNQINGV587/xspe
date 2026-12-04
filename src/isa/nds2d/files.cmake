# SPDX-License-Identifier: GPL-3.0-or-later
# The DS's two 2D engines (src/isa/nds2d/README.md): backgrounds, objects,
# windows, colour effects, mosaic, the display modes and the master
# brightness, a line at a time.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/obj.lisp
    ${CMAKE_CURRENT_LIST_DIR}/line.lisp)
