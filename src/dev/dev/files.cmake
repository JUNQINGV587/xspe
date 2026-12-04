# SPDX-License-Identifier: GPL-3.0-or-later
# The baseline device (dev.lisp): the register file, byte lanes, interrupt
# lines, DMA and refusals every device of src/dev derives from. A machine
# with devices lists it first among its XSPE_MACHINE_DEVICE_AREAS.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dev.lisp)
