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
lps3_ecl_test(spirv_sem ${LPS3_LISP} ${spv_dir}/sem.lisp)

# ECL only (too large for ctil's evaluator until it has a GC): every
# semantics on many types and float environments, vector lanes against the
# scalar instances
if(LPS3_ECL)
    set(spv_ecl_loads)
    foreach(f ${LPS3_LISP} ${spv_dir}/semall.lisp)
        list(APPEND spv_ecl_loads --load ${f})
    endforeach()
    add_test(NAME spirv_semall_ecl
        COMMAND ${LPS3_ECL} --norc -q
            --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
            ${spv_ecl_loads} --eval "(ext:quit 0)")
endif()
