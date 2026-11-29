# SPDX-License-Identifier: GPL-3.0-or-later
# vkgen: the Vulkan registry (vk.xml) -> src/target/vk/gen/*.lisp.
# Built only with -DLPS3_REGEN=ON, where cmake/deps.cmake provides the registry.
add_executable(vkgen vkgen.c)
target_compile_options(vkgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json lps3_cpm_json)
string(JSON LPS3_VULKAN_HEADERS_VERSION GET "${lps3_cpm_json}" vulkan-headers version)
set(LPS3_VKGEN_ARGS -v ${LPS3_VULKAN_HEADERS_VERSION} CACHE INTERNAL "")

# rewrite the committed files (then review and commit them)
add_custom_target(vk_gen
    COMMAND vkgen ${LPS3_VKGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/target/vk/gen ${LPS3_VK_REGISTRY}
    COMMENT "Regenerating src/target/vk/gen from Vulkan-Headers ${LPS3_VULKAN_HEADERS_VERSION}")
