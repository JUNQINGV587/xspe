# SPDX-License-Identifier: GPL-3.0-or-later
# The PlayStation 5 machine (README.md): what differs from the PS4 on top of
# the shared Orbis loader and kernel. The entry (main.lisp) is
# XSPE_MACHINE_MAIN.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp)
