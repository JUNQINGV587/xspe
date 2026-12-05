# SPDX-License-Identifier: GPL-3.0-or-later
# the ISA's name in pair file names (src/isel/spuspv.lisp ...)
set(XSPE_PAIR_NAME_spirv spv)
# XSPE_COST_GPU: the SPIR-V cost model the build loads (cost/<model>.lisp,
# docs/cost.md) when SPIR-V is a GPU host of the build; else its default.
# auto (the default): the model of the build's Vulkan GPU (cmake/hostgpu.cmake),
# generic (the median of the measured cards) when it has none
file(GLOB xspe_gpu_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/cost ${CMAKE_CURRENT_LIST_DIR}/cost/*.lisp)
list(TRANSFORM xspe_gpu_models REPLACE "\\.lisp$" "")
set(xspe_spirv_cost gt1030)
if("spirv" IN_LIST XSPE_GPU_ISAS)
    set(XSPE_COST_GPU auto CACHE STRING "SPIR-V cost model: src/isa/spirv/cost/<model>.lisp, or auto")
    set_property(CACHE XSPE_COST_GPU PROPERTY STRINGS auto ${xspe_gpu_models})
    set(xspe_spirv_cost ${XSPE_COST_GPU})
    if(xspe_spirv_cost STREQUAL "auto")
        if(NOT XSPE_HOST_COST_GPU)
            message(FATAL_ERROR "src/isa/spirv/files.cmake: no XSPE_HOST_COST_GPU (cmake/hostgpu.cmake)")
        endif()
        set(xspe_spirv_cost ${XSPE_HOST_COST_GPU})
    endif()
    if(NOT xspe_spirv_cost IN_LIST xspe_gpu_models)
        message(FATAL_ERROR "XSPE_COST_GPU=${xspe_spirv_cost}: no such model (${xspe_gpu_models})")
    endif()
    # the build's own choice (the cache's; the tests pin theirs in a variable) said once, beside auto's
    get_property(xspe_gpu_said GLOBAL PROPERTY XSPE_COST_GPU_SAID)
    if(NOT xspe_gpu_said AND NOT "$CACHE{XSPE_COST_GPU}" STREQUAL "auto"
       AND NOT "$CACHE{XSPE_COST_GPU}" STREQUAL "${XSPE_HOST_COST_GPU}")
        set_property(GLOBAL PROPERTY XSPE_COST_GPU_SAID TRUE)
        message(STATUS "GPU cost model: $CACHE{XSPE_COST_GPU} (XSPE_COST_GPU); auto would take "
            "${XSPE_HOST_COST_GPU} (${XSPE_HOST_COST_GPU_WHY})")
    endif()
endif()
list(APPEND XSPE_LISP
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
    ${CMAKE_CURRENT_LIST_DIR}/cost/${xspe_spirv_cost}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
