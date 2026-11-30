# SPDX-License-Identifier: GPL-3.0-or-later
# SPIR-V: grammar, semantics and the module encoder, through ctil and ECL.
set(spv_dir ${CMAKE_CURRENT_LIST_DIR})
lps3_ecl_test(spirv_grammar ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/grammar.lisp)

# the committed src/isa/spirv/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET spvgen)
    add_test(NAME spirv_gen_fresh
        COMMAND ${CMAKE_COMMAND} -DSPVGEN=$<TARGET_FILE:spvgen> "-DARGS=${LPS3_SPVGEN_ARGS}"
            -DCORE=${LPS3_SPIRV_GRAMMAR} -DGLSL=${LPS3_SPIRV_GLSL}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spvgen -DREF=${PROJECT_SOURCE_DIR}/src/isa/spirv/gen
            -P ${spv_dir}/regen.cmake)
endif()
lps3_ecl_test(spirv_sem ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/sem.lisp)

# every componentwise semantics on many types and float environments,
# vector lanes against the scalar instances
lps3_ecl_test(spirv_semall ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/semall.lisp)

# the run-time encoder: a compute module's words (ctil = ECL), then the
# same module written by both, compared byte for byte and validated
lps3_ecl_test(spirv_module ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/module.lisp)
find_program(LPS3_SPIRV_VAL spirv-val)
if(LPS3_ECL)
    add_test(NAME spirv_module_val
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL} -DVAL=${LPS3_SPIRV_VAL}
            "-DINPUT=${LPS3_CORE};${LPS3_SPIRV};${spv_dir}/module.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spirv
            -P ${spv_dir}/modval.cmake)
endif()

# the cost model the build selected (LPS3_COST_GPU)
lps3_ecl_test(spirv_cost ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/cost.lisp)
