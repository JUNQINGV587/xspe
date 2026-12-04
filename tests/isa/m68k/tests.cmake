# SPDX-License-Identifier: GPL-3.0-or-later
# The 680x0 (src/isa/m68k): semantics on sample values in every model
# (results, condition codes, exceptions and frames), decoding against GNU
# as, and gen/ against a fresh run of m68kgen.
set(m68k_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(m68k_sem ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/run.lisp ${m68k_t}/sem.lisp)
# the FPU: results, FPSR, conditionals, FSAVE frames, the 68040/060 traps
xspe_eval_test(m68k_fpu ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/run.lisp ${m68k_t}/fpu.lisp)
# the 68040's and 68060's MMU: transparent translation, the table search, faults
xspe_eval_test(m68k_mmu ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/run.lisp ${m68k_t}/mmu.lisp)
# a program assembled by m68k-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(m68k_prog ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/prog.lisp ${m68k_t}/main.lisp)
xspe_lower_test(m68k ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/prog.lisp)
# an FPU program, run by every model with an FPU: evaluated and lowered to C
xspe_eval_test(m68k_fpuprog ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/fpuprog.lisp ${m68k_t}/main.lisp)
xspe_lower_test(m68k_fpu ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/fpuprog.lisp)

# Decoding against the GNU assembler: enc/*.s assembled and disassembled by
# a 680x0 binutils (XSPE_M68K_TOOLCHAIN, m68k-elf-as and m68k-elf-objdump;
# skipped when absent), each instruction decoded by every model of its
# group (enc.lisp).
set(XSPE_M68K_TOOLCHAIN $ENV{HOME}/xpos/work/toolchain/bin CACHE PATH
    "a directory with m68k-elf-as and m68k-elf-objdump, for the test m68k_enc")
if(EXISTS ${XSPE_M68K_TOOLCHAIN}/m68k-elf-as AND EXISTS ${XSPE_M68K_TOOLCHAIN}/m68k-elf-objdump)
    set(m68k_cases ${CMAKE_CURRENT_BINARY_DIR}/m68k/enccases.lisp)
    add_test(NAME m68k_enc_cases
        COMMAND ${CMAKE_COMMAND} -DAS=${XSPE_M68K_TOOLCHAIN}/m68k-elf-as
            -DOBJDUMP=${XSPE_M68K_TOOLCHAIN}/m68k-elf-objdump -DSRC=${m68k_t}/enc -DOUT=${m68k_cases}
            -P ${m68k_t}/enccases.cmake)
    set_tests_properties(m68k_enc_cases PROPERTIES FIXTURES_SETUP m68k_enccases)
    xspe_eval_test(m68k_enc ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/run.lisp ${m68k_cases} ${m68k_t}/enc.lisp)
    set_tests_properties(m68k_enc PROPERTIES FIXTURES_REQUIRED m68k_enccases)
endif()

# the committed src/isa/m68k/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET m68kgen)
    add_test(NAME m68k_regen
        COMMAND ${CMAKE_COMMAND} -DM68KGEN=$<TARGET_FILE:m68kgen> "-DARGS=${XSPE_M68KGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/m68kgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/m68k/gen/opcodes.lisp -P ${m68k_t}/regen.cmake)
endif()
