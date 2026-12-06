# SPDX-License-Identifier: GPL-3.0-or-later
# The Xbox's GPU, the NVIDIA NV2A (README.md): MMIO, the PFIFO pusher, the Kelvin methods,
# the vertex program.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mmio.lisp)
