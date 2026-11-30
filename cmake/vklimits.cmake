# SPDX-License-Identifier: GPL-3.0-or-later
# The build's Vulkan limits (src/isa/vk/limits.lisp, src/isa/vk/README.md "Limits").
# A build is made for one system: its limits are resolved here, at configure
# time, and are constants of the generated code.
#
#   LPS3_VK_LIMITS  device: the values of `vulkaninfo --json` for GPU LPS3_VK_GPU,
#                   checked against the spec (the default when vulkaninfo runs)
#                   spec: the spec's requirements at LPS3_VK_API (any conforming GPU)
#   LPS3_VK_API     the core version the build targets (1.3)
#   LPS3_VK_GPU     vulkaninfo's GPU index (0)
#
# Writes <build>/gen/vklimits.lisp (LPS3_VK_LIMITS_LISP, loaded after
# src/isa/vk/gen/limits.lisp), <build>/gen/vklimits.h (the same values as
# C #defines, in LPS3_GEN_DIR) and, for a device, <build>/gen/vkformats.lisp
# (LPS3_VK_FORMATS_LISP, its format features). The target vk_limits redoes it
# at every build, so a new driver is seen; files change only when the
# values do.
include_guard(GLOBAL)
set(LPS3_VK_API "1.3" CACHE STRING "the Vulkan core version the build targets (its spec requirements apply)")
set(LPS3_VK_GPU 0 CACHE STRING "the GPU (vulkaninfo's index) a device build takes its limits from")
find_program(LPS3_VULKANINFO vulkaninfo)
if(NOT DEFINED CACHE{LPS3_VK_LIMITS})
    set(lps3_vk_default spec)
    if(LPS3_VULKANINFO)
        execute_process(COMMAND ${LPS3_VULKANINFO} --summary RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
        if(rc EQUAL 0)
            set(lps3_vk_default device)
        endif()
    endif()
    set(LPS3_VK_LIMITS ${lps3_vk_default} CACHE STRING
        "where the Vulkan limits come from: device (vulkaninfo of LPS3_VK_GPU) or spec (the spec's minimums)")
endif()
set_property(CACHE LPS3_VK_LIMITS PROPERTY STRINGS device spec)
if(NOT LPS3_VK_LIMITS MATCHES "^(device|spec)$")
    message(FATAL_ERROR "LPS3_VK_LIMITS=${LPS3_VK_LIMITS}: device or spec")
endif()
if(LPS3_VK_LIMITS STREQUAL "device" AND NOT LPS3_VULKANINFO)
    message(FATAL_ERROR "LPS3_VK_LIMITS=device needs vulkaninfo (or -DLPS3_VK_LIMITS=spec)")
endif()

set(LPS3_GEN_DIR ${PROJECT_BINARY_DIR}/gen)
set(LPS3_VK_LIMITS_LISP ${LPS3_GEN_DIR}/vklimits.lisp)
set(LPS3_VK_FORMATS_LISP "")
if(LPS3_VK_LIMITS STREQUAL "device")
    set(LPS3_VK_FORMATS_LISP ${LPS3_GEN_DIR}/vkformats.lisp)
endif()
set(lps3_vkdevice_args -DMODE=${LPS3_VK_LIMITS} -DSPEC=${PROJECT_SOURCE_DIR}/src/isa/vk/gen/limits.lisp
    -DAPI=${LPS3_VK_API} -DPREFIX=${LPS3_PREFIX} -DOUT=${LPS3_GEN_DIR}
    -DVULKANINFO=${LPS3_VULKANINFO} -DGPU=${LPS3_VK_GPU} -P ${CMAKE_CURRENT_LIST_DIR}/vkdevice.cmake)
set(lps3_vk_gpu_note "")
if(LPS3_VK_LIMITS STREQUAL "device")
    set(lps3_vk_gpu_note ", GPU ${LPS3_VK_GPU}")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} ${lps3_vkdevice_args} COMMAND_ERROR_IS_FATAL ANY)
message(STATUS "Vulkan limits: ${LPS3_VK_LIMITS} (Vulkan ${LPS3_VK_API}${lps3_vk_gpu_note}), ${LPS3_VK_LIMITS_LISP}")
add_custom_target(vk_limits ALL COMMAND ${CMAKE_COMMAND} ${lps3_vkdevice_args}
    COMMENT "Vulkan limits (${LPS3_VK_LIMITS})" VERBATIM)
