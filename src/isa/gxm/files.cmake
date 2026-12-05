# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's GPU as the SceGxm interface drives it (README.md): programs (GXP), formats, layouts, texture
# control words, the state, its derivation into the abstract graphics state, SceGxm's commands as instructions.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gxp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/layout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/texture.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/derive.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmd.lisp)
# the planner, which inverts the commands (plan.lisp): where the SGX is the build's GPU host
set(XSPE_GXM_PLAN ${CMAKE_CURRENT_LIST_DIR}/plan.lisp)
if("gxm" IN_LIST XSPE_GPU_ISAS)
    list(APPEND XSPE_LISP ${XSPE_GXM_PLAN})
endif()
