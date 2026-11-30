# SPDX-License-Identifier: GPL-3.0-or-later
# MIPS (src/isa/mips): encodings against LLVM's and the decoder per model,
# semantics on sample values in every model, a program run by both models'
# interpreters (ctil --eval, and lowered to C), and gen/ against a fresh
# run of mipsgen.
set(mips_t ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(mips_enc ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/enc.lisp)
lps3_eval_test(mips_sem ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/sem.lisp)
lps3_eval_test(mips_prog ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/prog.lisp ${mips_t}/run.lisp)
lps3_lower_test(mips ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/prog.lisp)

# the committed src/isa/mips/gen against a fresh run of the generator
if(LPS3_REGEN AND TARGET mipsgen)
    add_test(NAME mips_regen
        COMMAND ${CMAKE_COMMAND} -DMIPSGEN=$<TARGET_FILE:mipsgen> "-DARGS=${LPS3_MIPSGEN_ARGS}"
            -DOPC=${LPS3_MIPS_OPC} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mipsgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/mips/gen/opcodes.lisp -P ${mips_t}/regen.cmake)
endif()

# the R3000A (the PS1's CPU): MIPS I complete, against LLVM and the manuals
lps3_eval_test(mips_enc1 ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/enc1.lisp)
lps3_eval_test(mips_sem1 ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/sem1.lisp)
if(r3000a IN_LIST LPS3_MIPS_MODELS)
    # the load delay slot: evaluated and lowered
    lps3_eval_test(mips_delay ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/delay.lisp ${mips_t}/run.lisp)
    lps3_lower_test(mips_delay ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/delay.lisp)
    # coprocessor 0: exceptions, interrupts
    lps3_eval_test(mips_cop0 ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/cop0.lisp)
    # the GTE on values from [PSXSPX]
    lps3_eval_test(mips_gte ${LPS3_CORE} ${LPS3_MIPS} ${mips_t}/gte.lisp)
endif()

