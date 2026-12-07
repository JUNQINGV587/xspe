# SPDX-License-Identifier: GPL-3.0-or-later
# The 680x0 (src/isa/m68k): semantics on sample values in every model
# (results, condition codes, exceptions and frames), decoding against GNU
# as, and gen/ against a fresh run of m68kgen.
set(m68k_t ${CMAKE_CURRENT_LIST_DIR})
# all 15 models without a machine's bus: a machine build (XSPE_MACHINE=md) narrows XSPE_M68K_MODELS and sets XSPE_M68K_BUS
set(m68k_all m68000 m68008 m68010 m68ec020 m68020 m68ec030 m68030 m68ec040 m68lc040 m68040 m68ec060 m68lc060 m68060 cpu32 scc68070)
xspe_m68k_files(m68k_all_l "${m68k_all}")
xspe_eval_test(m68k_sem ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/run.lisp ${m68k_t}/sem.lisp)
# the FPU: results, FPSR, conditionals, FSAVE frames, the 68040/060 traps
xspe_eval_test(m68k_fpu ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/run.lisp ${m68k_t}/fpu.lisp)
# the 68040's and 68060's MMU: transparent translation, the table search, faults
xspe_eval_test(m68k_mmu ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/run.lisp ${m68k_t}/mmu.lisp)
# a program assembled by m68k-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(m68k_prog ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/prog.lisp ${m68k_t}/main.lisp)
# lowered in four tests, each over a group of the build's models with one 68020-or-later FPU model in it
# (one C file of all 15 models took a minute of cc); each model prints the lines it prints alone
set(m68k_lower_a m68000 m68008 m68010 m68020)
set(m68k_lower_b m68ec020 m68ec030 m68030 cpu32)
set(m68k_lower_c m68ec040 m68lc040 m68040)
set(m68k_lower_d m68ec060 m68lc060 m68060 scc68070)
foreach(m ${XSPE_M68K_MODELS})
    if(NOT m IN_LIST m68k_lower_a AND NOT m IN_LIST m68k_lower_b AND NOT m IN_LIST m68k_lower_c
       AND NOT m IN_LIST m68k_lower_d)
        message(FATAL_ERROR "tests/isa/m68k/tests.cmake: the model ${m} of XSPE_M68K_MODELS is in no lowering group")
    endif()
endforeach()
foreach(g a b c d)
    set(models)
    foreach(m ${XSPE_M68K_MODELS})
        if(m IN_LIST m68k_lower_${g})
            list(APPEND models ${m})
        endif()
    endforeach()
    if(models)
        xspe_m68k_files(m68k_lower_files "${models}")
        xspe_lower_test(m68k_${g} ${XSPE_CORE} ${m68k_lower_files} ${m68k_t}/prog.lisp)
    endif()
endforeach()
# an FPU program, run by every model with an FPU: evaluated, and lowered to C in a test per model with only
# that model's files (one C file of the four took 15 s of cc); each prints the line it printed with the others
xspe_eval_test(m68k_fpuprog ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/fpuprog.lisp ${m68k_t}/main.lisp)
foreach(m m68020 m68030 m68040 m68060)
    if(m IN_LIST XSPE_M68K_MODELS)
        xspe_m68k_files(m68k_fpu_files "${m}")
        xspe_lower_test(m68k_fpu_${m} ${XSPE_CORE} ${m68k_fpu_files} ${m68k_t}/fpuprog.lisp)
    endif()
endforeach()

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
    xspe_eval_test(m68k_enc ${XSPE_CORE} ${m68k_all_l} ${m68k_t}/run.lisp ${m68k_cases} ${m68k_t}/enc.lisp)
    set_tests_properties(m68k_enc PROPERTIES FIXTURES_REQUIRED m68k_enccases)
endif()

# the committed src/isa/m68k/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET m68kgen)
    add_test(NAME m68k_regen
        COMMAND ${CMAKE_COMMAND} -DM68KGEN=$<TARGET_FILE:m68kgen> "-DARGS=${XSPE_M68KGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/m68kgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/m68k/gen/opcodes.lisp -P ${m68k_t}/regen.cmake)
endif()
