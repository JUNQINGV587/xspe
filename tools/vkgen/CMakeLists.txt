# SPDX-License-Identifier: GPL-3.0-or-later
# vkgen: the Vulkan registry (vk.xml) -> src/isa/vk/gen/*.lisp.
# Built only with -DLPS3_REGEN=ON, where cmake/deps.cmake provides the registry.
add_executable(vkgen vkgen.c)
target_compile_options(vkgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json lps3_cpm_json)
string(JSON LPS3_VULKAN_HEADERS_VERSION GET "${lps3_cpm_json}" vulkan-headers version)
set(LPS3_VKGEN_ARGS -v ${LPS3_VULKAN_HEADERS_VERSION} CACHE INTERNAL "")

# rewrite the committed files (then review and commit them)
add_custom_target(vk_gen
    COMMAND vkgen ${LPS3_VKGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/vk/gen ${LPS3_VK_REGISTRY}
    COMMENT "Regenerating src/isa/vk/gen from Vulkan-Headers ${LPS3_VULKAN_HEADERS_VERSION}")

# the spec's required limits and features: Vulkan-Profiles' minimum-requirements
# profile + vk.xml -> src/isa/vk/gen/limits.lisp (a CMake script, no build)
string(JSON LPS3_VULKAN_PROFILES_VERSION GET "${lps3_cpm_json}" vulkan-profiles version)
set(LPS3_VKLIMITS_GEN_ARGS -DPROFILE=${LPS3_VK_MIN_PROFILE} -DXML=${LPS3_VK_REGISTRY}
    -DPROFILES_VERSION=${LPS3_VULKAN_PROFILES_VERSION} -DHEADERS_VERSION=${LPS3_VULKAN_HEADERS_VERSION}
    CACHE INTERNAL "")
add_custom_target(vk_limits_gen
    COMMAND ${CMAKE_COMMAND} ${LPS3_VKLIMITS_GEN_ARGS} -DOUT=${PROJECT_SOURCE_DIR}/src/isa/vk/gen/limits.lisp
        -P ${CMAKE_CURRENT_SOURCE_DIR}/limits.cmake
    COMMENT "Regenerating src/isa/vk/gen/limits.lisp from Vulkan-Profiles ${LPS3_VULKAN_PROFILES_VERSION}")
