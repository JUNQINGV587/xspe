# SPDX-License-Identifier: GPL-3.0-or-later
# LPS3_COST_CPU: the x86-64 cost model the build loads (cost/<model>.lisp,
# docs/cost.md) when x86 is the build's CPU host; loaded for its tests only
# (another host), x86 takes its default model
file(GLOB lps3_cpu_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/cost ${CMAKE_CURRENT_LIST_DIR}/cost/*.lisp)
list(REMOVE_ITEM lps3_cpu_models xclass.lisp)
list(TRANSFORM lps3_cpu_models REPLACE "\\.lisp$" "")
set(lps3_x86_cost znver4)
# without x86 as the CPU host: every feature (no code runs on it)
set(lps3_x86_hostcpu ${CMAKE_CURRENT_LIST_DIR}/hostall.lisp)
if(LPS3_HOST STREQUAL "x86")
    # auto: the model of the building CPU's core (cmake/hostcpu.cmake), znver4 when none matches
    set(LPS3_COST_CPU auto CACHE STRING "x86-64 cost model: src/isa/x86/cost/<model>.lisp, or auto")
    set_property(CACHE LPS3_COST_CPU PROPERTY STRINGS auto ${lps3_cpu_models})
    set(lps3_x86_cost ${LPS3_COST_CPU})
    if(lps3_x86_cost STREQUAL "auto")
        set(lps3_x86_cost ${LPS3_HOST_COST_CPU})
    endif()
    if(NOT lps3_x86_cost IN_LIST lps3_cpu_models)
        message(FATAL_ERROR "LPS3_COST_CPU=${lps3_x86_cost}: no such model (${lps3_cpu_models})")
    endif()
    # the build CPU's features (cmake/hostcpu.cmake); tests pin their own
    if(NOT LPS3_HOST_CPU_LISP)
        message(FATAL_ERROR "src/isa/x86/files.cmake: no LPS3_HOST_CPU_LISP (cmake/hostcpu.cmake)")
    endif()
    set(lps3_x86_hostcpu ${LPS3_HOST_CPU_LISP})
endif()
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/flags.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defx86.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hostcpu.lisp
    ${lps3_x86_hostcpu}
    ${CMAKE_CURRENT_LIST_DIR}/gen/gp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/sse.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/avx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/unread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/enc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tables.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/xclass.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/${lps3_x86_cost}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
