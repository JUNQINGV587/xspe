# SPDX-License-Identifier: GPL-3.0-or-later
# the ISA's name in pair file names (src/isel/spuspv.lisp ...)
set(LPS3_PAIR_NAME_spirv spv)
# LPS3_COST_GPU: the SPIR-V cost model the build loads (cost/<model>.lisp,
# docs/cost.md) when SPIR-V is a GPU host of the build; else its default
file(GLOB lps3_gpu_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/cost ${CMAKE_CURRENT_LIST_DIR}/cost/*.lisp)
list(TRANSFORM lps3_gpu_models REPLACE "\\.lisp$" "")
set(lps3_spirv_cost gt1030)
if("spirv" IN_LIST LPS3_GPU_ISAS)
    set(LPS3_COST_GPU ${lps3_spirv_cost} CACHE STRING "SPIR-V cost model: src/isa/spirv/cost/<model>.lisp")
    set_property(CACHE LPS3_COST_GPU PROPERTY STRINGS ${lps3_gpu_models})
    if(NOT LPS3_COST_GPU IN_LIST lps3_gpu_models)
        message(FATAL_ERROR "LPS3_COST_GPU=${LPS3_COST_GPU}: no such model (${lps3_gpu_models})")
    endif()
    set(lps3_spirv_cost ${LPS3_COST_GPU})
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
    ${CMAKE_CURRENT_LIST_DIR}/cost/${lps3_spirv_cost}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
