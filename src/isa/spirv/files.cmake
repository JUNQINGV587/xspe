# SPDX-License-Identifier: GPL-3.0-or-later
# LPS3_COST_GPU: the SPIR-V cost model the build loads (cost/<model>.lisp, docs/cost.md)
file(GLOB lps3_gpu_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/cost ${CMAKE_CURRENT_LIST_DIR}/cost/*.lisp)
list(TRANSFORM lps3_gpu_models REPLACE "\\.lisp$" "")
set(LPS3_COST_GPU gt1030 CACHE STRING "SPIR-V cost model: src/isa/spirv/cost/<model>.lisp")
set_property(CACHE LPS3_COST_GPU PROPERTY STRINGS ${lps3_gpu_models})
if(NOT LPS3_COST_GPU IN_LIST lps3_gpu_models)
    message(FATAL_ERROR "LPS3_COST_GPU=${LPS3_COST_GPU}: no such model (${lps3_gpu_models})")
endif()
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/grammar.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/kinds.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/insts.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/glsl450.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/int.lisp
    ${CMAKE_CURRENT_LIST_DIR}/flt.lisp
    ${CMAKE_CURRENT_LIST_DIR}/comp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ext450.lisp
    ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
    ${CMAKE_CURRENT_LIST_DIR}/shade.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/${LPS3_COST_GPU}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
