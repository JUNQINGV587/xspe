# SPDX-License-Identifier: GPL-3.0-or-later
# spvgen: the SPIR-V grammar (SPIRV-Headers JSON) -> src/target/spirv/gen/*.lisp.
# Built only with -DLPS3_REGEN=ON, where cmake/deps.cmake provides the grammar.
add_executable(spvgen spvgen.c)
target_compile_options(spvgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json lps3_cpm_json)
string(JSON LPS3_SPIRV_HEADERS_VERSION GET "${lps3_cpm_json}" spirv-headers version)
get_filename_component(lps3_spirv_dir ${LPS3_SPIRV_GRAMMAR} DIRECTORY)
set(LPS3_SPIRV_GLSL ${lps3_spirv_dir}/extinst.glsl.std.450.grammar.json CACHE INTERNAL "GLSL.std.450 grammar")
set(LPS3_SPVGEN_ARGS -v ${LPS3_SPIRV_HEADERS_VERSION} CACHE INTERNAL "")

# rewrite the committed files (then review and commit them)
add_custom_target(spirv_gen
    COMMAND spvgen ${LPS3_SPVGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/target/spirv/gen
        ${LPS3_SPIRV_GRAMMAR} ${LPS3_SPIRV_GLSL}
    COMMENT "Regenerating src/target/spirv/gen from SPIRV-Headers ${LPS3_SPIRV_HEADERS_VERSION}")
