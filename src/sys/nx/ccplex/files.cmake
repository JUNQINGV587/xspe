# SPDX-License-Identifier: GPL-3.0-or-later
# The T210's CCPLEX: four Cortex-A57s (src/isa/a64, the a57 model) on the
# SoC's bus (sys/nx/soc), stepped beside the BPMP (sys/nx/bpmp, which loads
# after this area). A device area: in the lle mode only.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ccplex.lisp)
