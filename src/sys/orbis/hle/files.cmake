# SPDX-License-Identifier: GPL-3.0-or-later
# The Orbis HLE (src/sys/<machine>/machine.cmake's XSPE_MACHINE_AREAS): the OS's
# libraries by NID, shared by the PS4 and the PS5. The loader, the CPU and
# the memory map (src/sys/orbis) do not depend on it: they call its hooks
# (hle-resolve, hle-call, orbis-exit-thunk), which do nothing without it.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/hle.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kernel.lisp
    ${CMAKE_CURRENT_LIST_DIR}/posix.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/libc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/math.lisp
    ${CMAKE_CURRENT_LIST_DIR}/services.lisp
    ${CMAKE_CURRENT_LIST_DIR}/savedata.lisp
    ${CMAKE_CURRENT_LIST_DIR}/equeue.lisp
    ${CMAKE_CURRENT_LIST_DIR}/net.lisp
    ${CMAKE_CURRENT_LIST_DIR}/videoout.lisp)
