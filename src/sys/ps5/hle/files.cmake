# SPDX-License-Identifier: GPL-3.0-or-later
# The PS5's HLE (an HLE area, src/sys/ps5/machine.cmake): its own libraries
# by NID. Nothing of the machine depends on it; in a build with the hle
# switch off (XSPE_MODE=lle) it is left out.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/nid.lisp)
