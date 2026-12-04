# SPDX-License-Identifier: GPL-3.0-or-later
# The building GPU's cost model, for XSPE_COST_GPU=auto (src/isa/spirv/files.cmake,
# docs/cost.md). Like the CPU's (hostcpu.cmake), a build-time constant: the
# build is made for the system that builds it (README).
#
# Reads the device cmake/vkdevice.cmake took the Vulkan limits from
# (<build>/gen/vkgpu.cmake: vulkaninfo's deviceName, vendorID and deviceID of
# XSPE_VK_GPU, written with XSPE_VK_LIMITS=device only) and sets
# XSPE_HOST_COST_GPU: the committed model of src/isa/spirv/cost measured on
# that card (cmake/costauto.cmake), or generic (the median of the measured
# cards) for any other GPU, no device (XSPE_VK_LIMITS=spec) or no vulkaninfo.
# Run after vklimits.cmake; a new GPU needs a new configure.
include_guard(GLOBAL)
include(${CMAKE_CURRENT_LIST_DIR}/costauto.cmake)
set(XSPE_VK_DEVICE_NAME "")
set(XSPE_VK_VENDOR_ID "")
set(XSPE_VK_DEVICE_ID "")
if(XSPE_VK_LIMITS STREQUAL "device" AND EXISTS ${XSPE_GEN_DIR}/vkgpu.cmake)
    include(${XSPE_GEN_DIR}/vkgpu.cmake)
endif()
xspe_cost_gpu_for(XSPE_HOST_COST_GPU "${XSPE_VK_VENDOR_ID}" "${XSPE_VK_DEVICE_NAME}" ${PROJECT_SOURCE_DIR})

if(XSPE_VK_DEVICE_NAME STREQUAL "")
    message(STATUS "Build GPU: no Vulkan device (XSPE_VK_LIMITS=${XSPE_VK_LIMITS}), cost model ${XSPE_HOST_COST_GPU}")
else()
    set(xspe_hg_ids "")
    if(XSPE_VK_VENDOR_ID MATCHES "^[0-9]+$" AND XSPE_VK_DEVICE_ID MATCHES "^[0-9]+$")
        math(EXPR xspe_hg_v "${XSPE_VK_VENDOR_ID}" OUTPUT_FORMAT HEXADECIMAL)
        math(EXPR xspe_hg_d "${XSPE_VK_DEVICE_ID}" OUTPUT_FORMAT HEXADECIMAL)
        set(xspe_hg_ids " (vendor ${xspe_hg_v}, device ${xspe_hg_d})")
    endif()
    set(xspe_hg_why "")
    if(XSPE_HOST_COST_GPU STREQUAL "generic")
        set(xspe_hg_why " (no model was measured on it)")
    endif()
    message(STATUS "Build GPU: Vulkan GPU ${XSPE_VK_GPU}, ${XSPE_VK_DEVICE_NAME}${xspe_hg_ids}, "
        "cost model ${XSPE_HOST_COST_GPU}${xspe_hg_why}")
endif()

set(XSPE_MTL_DEVICE_NAME "")
set(XSPE_MTL_REGISTRY_ID "")
set(XSPE_MTL_DEVICE_FAMILY "${XSPE_MTL_FAMILY}")
if(XSPE_MTL_LIMITS STREQUAL "device" AND EXISTS ${XSPE_GEN_DIR}/mtlgpu.cmake)
    include(${XSPE_GEN_DIR}/mtlgpu.cmake)
    message(STATUS "Build Metal GPU: Metal GPU ${XSPE_MTL_GPU}, ${XSPE_MTL_DEVICE_NAME} (${XSPE_MTL_DEVICE_FAMILY})")
else()
    message(STATUS "Build Metal GPU: spec baseline (${XSPE_MTL_FAMILY})")
endif()
