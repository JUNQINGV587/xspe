# SPDX-License-Identifier: GPL-3.0-or-later
# RV64, the skeleton of a new ISA (docs/isa.md): encodings against LLVM's and
# the decoder, semantics on sample values, a program run by the interpreter
# (ctil --eval, and lowered to C), and gen/ against a fresh run of rvgen.
set(rv64_t ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(rv64_enc ${LPS3_CORE} ${LPS3_RV64} ${rv64_t}/enc.lisp)
lps3_eval_test(rv64_sem ${LPS3_CORE} ${LPS3_RV64} ${rv64_t}/sem.lisp)
lps3_eval_test(rv64_prog ${LPS3_CORE} ${LPS3_RV64} ${rv64_t}/prog.lisp ${rv64_t}/run.lisp)
lps3_lower_test(rv64 ${LPS3_CORE} ${LPS3_RV64} ${rv64_t}/prog.lisp)

# the committed src/isa/rv64/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET rvgen)
    add_test(NAME rv64_regen
        COMMAND ${CMAKE_COMMAND} -DRVGEN=$<TARGET_FILE:rvgen> "-DARGS=${LPS3_RVGEN_ARGS}"
            -DOPCODES=${LPS3_RISCV_OPCODES_DIR} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rvgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/rv64/gen/opcodes.lisp -P ${rv64_t}/regen.cmake)
endif()
