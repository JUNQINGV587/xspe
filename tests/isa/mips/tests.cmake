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

# The GTE against an independent implementation: xps1emu's gte.c (the PS1
# emulator of xpos, derived from psxe), built on the host from
# LPS3_XPS1EMU_DIR by gtecases.cmake, which writes random cases that
# gtediff.lisp runs through the description, evaluated and lowered. Skipped
# when the directory has no gte.c.
set(LPS3_XPS1EMU_DIR $ENV{HOME}/xpos/src/bin/xps1emu CACHE PATH
    "xps1emu's sources (gte.c), the GTE reference of the test mips_gtediff")
if(r3000a IN_LIST LPS3_MIPS_MODELS AND EXISTS ${LPS3_XPS1EMU_DIR}/gte.c)
    set(mips_gtecases ${CMAKE_CURRENT_BINARY_DIR}/mips/gtecases.lisp)
    add_test(NAME mips_gtediff_cases
        COMMAND ${CMAKE_COMMAND} -DCC=${CMAKE_C_COMPILER} -DXPS1EMU=${LPS3_XPS1EMU_DIR}
            -DSRC=${mips_t}/gtediff.c -DOUT=${mips_gtecases} -DN=2000 -DSEED=1
            -P ${mips_t}/gtecases.cmake)
    set_tests_properties(mips_gtediff_cases PROPERTIES FIXTURES_SETUP mips_gtecases)
    lps3_eval_test(mips_gtediff ${LPS3_CORE} ${LPS3_MIPS} ${mips_gtecases} ${mips_t}/gtediff.lisp ${mips_t}/run.lisp)
    lps3_lower_test(mips_gtediff ${LPS3_CORE} ${LPS3_MIPS} ${mips_gtecases} ${mips_t}/gtediff.lisp)
    set_tests_properties(mips_gtediff lower_mips_gtediff PROPERTIES FIXTURES_REQUIRED mips_gtecases)
endif()
