# SPDX-License-Identifier: GPL-3.0-or-later
# Dependencies, pinned in cpmfile.json and fetched through cmake/cpmutil.
# A normal build needs none of them: what is derived from them (the Lisp of
# src/target/spirv/gen, src/target/x86/gen, src/target/vk/gen) is in the tree. LPS3_REGEN fetches the inputs so
# the generators and their regeneration tests can run.
include_guard(GLOBAL)
option(LPS3_REGEN "Fetch generator inputs (SPIR-V grammar, Intel SDM, Vulkan registry) and test the generated Lisp" OFF)
if(LPS3_REGEN)
    if(NOT DEFINED CPM_SOURCE_CACHE AND DEFINED ENV{CPM_SOURCE_CACHE})
        set(CPM_SOURCE_CACHE "$ENV{CPM_SOURCE_CACHE}" CACHE PATH "Directory to download CPM dependencies")
    endif()
    list(APPEND CMAKE_MODULE_PATH "${PROJECT_SOURCE_DIR}/cmake/cpmutil")
    include(CPMUtil)
    AddJsonPackage(NAME spirv-headers DOWNLOAD_ONLY FORCE_BUNDLED_PACKAGE ON)
    set(LPS3_SPIRV_GRAMMAR
        "${SPIRV-Headers_SOURCE_DIR}/include/spirv/unified1/spirv.core.grammar.json"
        CACHE INTERNAL "SPIR-V core grammar")
    message(STATUS "SPIR-V grammar: ${LPS3_SPIRV_GRAMMAR}")
    AddJsonPackage(NAME vulkan-headers DOWNLOAD_ONLY FORCE_BUNDLED_PACKAGE ON)
    set(LPS3_VK_REGISTRY "${Vulkan-Headers_SOURCE_DIR}/registry/vk.xml" CACHE INTERNAL "Vulkan registry")
    set(LPS3_VK_INCLUDE "${Vulkan-Headers_SOURCE_DIR}/include" CACHE INTERNAL "Vulkan headers of the registry")
    message(STATUS "Vulkan registry: ${LPS3_VK_REGISTRY}")
endif()
