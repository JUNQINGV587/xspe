# SPDX-License-Identifier: GPL-3.0-or-later
# SPIR-V: grammar, semantics and the module encoder, through ctil and ECL.
set(spv_dir ${CMAKE_CURRENT_LIST_DIR})
lps3_ecl_test(spirv_grammar ${LPS3_LISP} ${spv_dir}/grammar.lisp)

# the committed src/spirv/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET spvgen)
    add_test(NAME spirv_gen_fresh
        COMMAND ${CMAKE_COMMAND} -DSPVGEN=$<TARGET_FILE:spvgen> "-DARGS=${LPS3_SPVGEN_ARGS}"
            -DCORE=${LPS3_SPIRV_GRAMMAR} -DGLSL=${LPS3_SPIRV_GLSL}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spvgen -DREF=${PROJECT_SOURCE_DIR}/src/spirv/gen
            -P ${spv_dir}/regen.cmake)
endif()
