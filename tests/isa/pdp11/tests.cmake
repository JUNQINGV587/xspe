# SPDX-License-Identifier: GPL-3.0-or-later
# The PDP-11 family (src/isa/pdp11): semantics on hand-worked values in
# every model (results, condition codes, addressing modes, traps, the
# model differences), a program evaluated and lowered to C, and gen/ against a fresh run of pdp11gen.
set(pdp11_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(pdp11_sem ${XSPE_CORE} ${XSPE_PDP11} ${pdp11_t}/run.lisp ${pdp11_t}/sem.lisp)
# relocation on, an MMU abort's MMR0-MMR2, PIRQ, in every model with an MMU
xspe_eval_test(pdp11_mmu ${XSPE_CORE} ${XSPE_PDP11} ${pdp11_t}/run.lisp ${pdp11_t}/mmu.lisp)
# every encoder, and the timing tables' prices
xspe_eval_test(pdp11_enc ${XSPE_CORE} ${XSPE_PDP11} ${pdp11_t}/enc.lisp)
# a program assembled by pdp11-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(pdp11_prog ${XSPE_CORE} ${XSPE_PDP11} ${pdp11_t}/prog.lisp ${pdp11_t}/main.lisp)
xspe_lower_test(pdp11 ${XSPE_CORE} ${XSPE_PDP11} ${pdp11_t}/prog.lisp)

# the committed src/isa/pdp11/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET pdp11gen)
    add_test(NAME pdp11_regen
        COMMAND ${CMAKE_COMMAND} -DPDP11GEN=$<TARGET_FILE:pdp11gen> "-DARGS=${XSPE_PDP11GEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/pdp11gen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/pdp11/gen/opcodes.lisp -P ${pdp11_t}/regen.cmake)
endif()
