# SPDX-License-Identifier: GPL-3.0-or-later
# The Switch 2 machine (README.md), after Horizon's shared area
# (src/sys/horizon, with this machine's params.lisp: XSPE_HORIZON_PARAMS).
# The entry (main.lisp) is XSPE_MACHINE_MAIN.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp)
