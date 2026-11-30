# SPDX-License-Identifier: GPL-3.0-or-later
# SPIR-V: grammar, semantics and the module encoder (ctil --eval, golden output).
set(spv_dir ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(spirv_grammar ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/grammar.lisp)

# the committed src/isa/spirv/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET spvgen)
    add_test(NAME spirv_gen_fresh
        COMMAND ${CMAKE_COMMAND} -DSPVGEN=$<TARGET_FILE:spvgen> "-DARGS=${LPS3_SPVGEN_ARGS}"
            -DCORE=${LPS3_SPIRV_GRAMMAR} -DGLSL=${LPS3_SPIRV_GLSL}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spvgen -DREF=${PROJECT_SOURCE_DIR}/src/isa/spirv/gen
            -P ${spv_dir}/regen.cmake)
endif()
lps3_eval_test(spirv_sem ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/sem.lisp)

# every componentwise semantics on many types and float environments,
# vector lanes against the scalar instances
lps3_eval_test(spirv_semall ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/semall.lisp)

# the run-time encoder: a compute module's words, then the module written
# to a file, compared byte for byte with tests/golden/spirv_module_val.spv
# (under LPS3_ECL_ORACLE also with the one ECL writes) and validated
lps3_eval_test(spirv_module ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/module.lisp)
find_program(LPS3_SPIRV_VAL spirv-val)
set(modval_args -DCTIL=$<TARGET_FILE:ctil> -DVAL=${LPS3_SPIRV_VAL})
set(modval_input ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/module.lisp)
add_test(NAME spirv_module_val
    COMMAND ${CMAKE_COMMAND} ${modval_args} "-DINPUT=${modval_input}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spirv
        -DEXPECTED=${LPS3_GOLDEN_DIR}/spirv_module_val.spv -DACCEPT=${LPS3_ACCEPT} -P ${spv_dir}/modval.cmake)
set_tests_properties(spirv_module_val PROPERTIES LABELS golden)
if(LPS3_ECL_ORACLE)
    add_test(NAME spirv_module_val_ecl
        COMMAND ${CMAKE_COMMAND} ${modval_args} "-DINPUT=${modval_input}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/spirv_ecl -DECL=${LPS3_ECL}
            -P ${spv_dir}/modval.cmake)
    set_tests_properties(spirv_module_val_ecl PROPERTIES LABELS oracle)
endif()

# the cost model the build selected (LPS3_COST_GPU)
lps3_eval_test(spirv_cost ${LPS3_CORE} ${LPS3_SPIRV} ${spv_dir}/cost.lisp)
