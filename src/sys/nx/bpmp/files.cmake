# SPDX-License-Identifier: GPL-3.0-or-later
# The BPMP, an ARM7TDMI (src/isa/a32, the model arm7tdmi, with the a32-bus
# switch) running a payload on the T210's bus (sys/nx/soc): in the lle mode
# only, a device area of src/sys/nx/machine.cmake's.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/bpmp.lisp)
