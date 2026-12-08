# SPDX-License-Identifier: GPL-3.0-or-later
# The PS5's HLE (an HLE area, src/sys/ps5/machine.cmake): the functions of
# its libraries the PS4 does not have (VideoOut's version 2 buffers,
# libSceAgc and its register-default tables, libSceAmpr's file reads), after the Orbis HLE the two share (src/sys/orbis/hle), then
# the dispatch of every HLE function (the last file). Nothing of the
# machine depends on it; in a build with the hle switch off (XSPE_MODE=lle)
# it is left out.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/videoout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/agcregs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/agc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/agcdcb.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ampr.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dispatch.lisp)
