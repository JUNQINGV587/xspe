# SPDX-License-Identifier: GPL-3.0-or-later
# The N64's graphics microcode in HLE (src/sys/n64/gfx/README.md): with the
# n64-gfx switch only; check.lisp with n64-gfx-check only.
if(XSPE_N64_GFX_HLE)
    list(APPEND XSPE_LISP
        ${CMAKE_CURRENT_LIST_DIR}/package.lisp
        ${CMAKE_CURRENT_LIST_DIR}/vu.lisp
        ${CMAKE_CURRENT_LIST_DIR}/f3dex2.lisp
        ${CMAKE_CURRENT_LIST_DIR}/vtx.lisp
        ${CMAKE_CURRENT_LIST_DIR}/tri.lisp
        ${CMAKE_CURRENT_LIST_DIR}/task.lisp)
    if(XSPE_N64_GFX_CHECK)
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/check.lisp)
    endif()
endif()
