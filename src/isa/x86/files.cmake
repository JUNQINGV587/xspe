# SPDX-License-Identifier: GPL-3.0-or-later
# LPS3_COST_CPU: the x86-64 cost model the build loads (cost/<model>.lisp,
# docs/cost.md) when x86 is the build's CPU host; loaded for its tests only
# (another host), x86 takes its default model
file(GLOB lps3_cpu_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/cost ${CMAKE_CURRENT_LIST_DIR}/cost/*.lisp)
list(REMOVE_ITEM lps3_cpu_models xclass.lisp)
list(TRANSFORM lps3_cpu_models REPLACE "\\.lisp$" "")
set(lps3_x86_cost znver4)
if(LPS3_HOST STREQUAL "x86")
    set(LPS3_COST_CPU ${lps3_x86_cost} CACHE STRING "x86-64 cost model: src/isa/x86/cost/<model>.lisp")
    set_property(CACHE LPS3_COST_CPU PROPERTY STRINGS ${lps3_cpu_models})
    if(NOT LPS3_COST_CPU IN_LIST lps3_cpu_models)
        message(FATAL_ERROR "LPS3_COST_CPU=${LPS3_COST_CPU}: no such model (${lps3_cpu_models})")
    endif()
    set(lps3_x86_cost ${LPS3_COST_CPU})
endif()
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/flags.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defx86.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/gp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/sse.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/avx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/unread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/enc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tables.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/xclass.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/${lps3_x86_cost}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
