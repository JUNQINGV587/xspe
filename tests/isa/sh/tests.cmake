# SPDX-License-Identifier: GPL-3.0-or-later
# The SuperH family (src/isa/sh): semantics on hand-worked values in every
# model (results, T, delay slots, exceptions, interrupts), decoding against
# the binutils table, a program evaluated and lowered to C, and gen/
# against a fresh run of shgen.
set(sh_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(sh_sem ${XSPE_CORE} ${XSPE_SH} ${sh_t}/run.lisp ${sh_t}/sem.lisp)
# level 3 and 4 memory: P0-P4, the control registers, the UTLB, the store queues, the OC RAM
xspe_eval_test(sh_mmu ${XSPE_CORE} ${XSPE_SH} ${sh_t}/run.lisp ${sh_t}/mmu.lisp)
# the SH-4 FPU: IEEE cases by hand, the banks and pairs, FIPR/FTRV/FSCA/FSRRA against MAME's vectors (fpuref/)
xspe_eval_test(sh_fpu ${XSPE_CORE} ${XSPE_SH} ${sh_t}/run.lisp ${sh_t}/fpu.lisp)
# every table encoding and every 16-bit word, per model
xspe_eval_test(sh_enc ${XSPE_CORE} ${XSPE_SH} ${sh_t}/run.lisp ${sh_t}/enc.lisp)
# a program assembled by sh-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(sh_prog ${XSPE_CORE} ${XSPE_SH} ${sh_t}/prog.lisp ${sh_t}/main.lisp)
xspe_lower_test(sh ${XSPE_CORE} ${XSPE_SH} ${sh_t}/prog.lisp)
# an FPU program, run by every model with an FPU: evaluated and lowered to C
xspe_eval_test(sh_fpuprog ${XSPE_CORE} ${XSPE_SH} ${sh_t}/fpuprog.lisp ${sh_t}/main.lisp)
xspe_lower_test(sh_fpu ${XSPE_CORE} ${XSPE_SH} ${sh_t}/fpuprog.lisp)

# the committed src/isa/sh/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET shgen)
    add_test(NAME sh_regen
        COMMAND ${CMAKE_COMMAND} -DSHGEN=$<TARGET_FILE:shgen> "-DARGS=${XSPE_SHGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/shgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/sh/gen/opcodes.lisp -P ${sh_t}/regen.cmake)
endif()
