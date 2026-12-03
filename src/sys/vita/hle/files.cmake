# SPDX-License-Identifier: GPL-3.0-or-later
# The Vita's HLE (src/sys/vita/machine.cmake's XSPE_MACHINE_HLE_AREAS): the system's libraries by NID, the kernel's
# threads and objects, files, the system's services. The loader, the CPU, the memory map and the display
# (src/sys/vita) do not depend on it: they call its hooks (hle-resolve, hle-variable, hle-call, hle-tick,
# thread-returned, cpu-main-thread, hle-say-summary), which do nothing without it. The last file makes the dispatch.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/hle.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/guest.lisp
    ${CMAKE_CURRENT_LIST_DIR}/fiber.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kernel.lisp
    ${CMAKE_CURRENT_LIST_DIR}/io.lisp
    ${CMAKE_CURRENT_LIST_DIR}/clib.lisp
    ${CMAKE_CURRENT_LIST_DIR}/audio.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ngs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/audiodec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/movie.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sys.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gxm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/input.lisp
    ${CMAKE_CURRENT_LIST_DIR}/apputil.lisp
    ${CMAKE_CURRENT_LIST_DIR}/trophy.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dialog.lisp
    ${CMAKE_CURRENT_LIST_DIR}/net.lisp
    ${CMAKE_CURRENT_LIST_DIR}/misc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/module.lisp
    ${CMAKE_CURRENT_LIST_DIR}/resume.lisp
    ${CMAKE_CURRENT_LIST_DIR}/last.lisp)
