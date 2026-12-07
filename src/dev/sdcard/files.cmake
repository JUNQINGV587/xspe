# SPDX-License-Identifier: GPL-3.0-or-later
# An SD memory card (sdcard.lisp): its commands, registers and blocks, over
# a block medium of src/dev/blk (a machine lists dev/blk before it). An SD
# host controller (src/dev/sdhci) drives it.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sdcard.lisp)
