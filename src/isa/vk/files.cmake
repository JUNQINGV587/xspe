# SPDX-License-Identifier: GPL-3.0-or-later
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/registry.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/enums.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/types.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/structs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/cmds.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/dynstate.lisp
    ${CMAKE_CURRENT_LIST_DIR}/limits.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/limits.lisp
    ${LPS3_VK_LIMITS_LISP}
    ${CMAKE_CURRENT_LIST_DIR}/gen/formats.lisp
    ${CMAKE_CURRENT_LIST_DIR}/support/${LPS3_COST_GPU}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/layout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/arena.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defvk.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/pipe.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp
    ${CMAKE_CURRENT_LIST_DIR}/host.lisp
    ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sampler.lisp)
