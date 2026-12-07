# SPDX-License-Identifier: GPL-3.0-or-later
# Horizon's nn hooks (README.md), in load order: an area of its own, the hle
# switch's (src/sys/nx/machine.cmake's XSPE_MACHINE_HLE_AREAS), after the
# kernel's, whose HOOK-TRAP and HOOK-INSTALL dispatch.lisp defines again. The declarations are committed
# (gen/hooks.lisp, from tools/hookgen); the DEFHOOK bodies come next, and
# dispatch.lisp, made from the table and the bodies, stays last.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hook.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/hooks.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core.lisp
    ${CMAKE_CURRENT_LIST_DIR}/os.lisp
    ${CMAKE_CURRENT_LIST_DIR}/light.lisp
    ${CMAKE_CURRENT_LIST_DIR}/alloc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/libc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/libcstr.lisp
    ${CMAKE_CURRENT_LIST_DIR}/libcnum.lisp
    ${CMAKE_CURRENT_LIST_DIR}/pl.lisp
    ${CMAKE_CURRENT_LIST_DIR}/audio.lisp)
# the machine's own hooks (XSPE_NN_HOOK_AREAS, from its machine.cmake or a test,
# src/<area>): their DEFHOOK bodies come before the dispatch. The Switch's is
# its NVN layer (src/sys/nx/nvn).
foreach(area ${XSPE_NN_HOOK_AREAS})
    include(${CMAKE_CURRENT_LIST_DIR}/../../../${area}/files.cmake)
endforeach()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/dispatch.lisp)
