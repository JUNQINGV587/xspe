# SPDX-License-Identifier: GPL-3.0-or-later
# SM53 (docs/a64-from-sail.md): the hand-written semantics on sample values.
set(sm53_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(sm53_sem ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/sem.lisp)
# an lle build's SM53 (a build model with devices before it): a misaligned LDG faults (Maty's answer 6 to 9b)
xspe_eval_test(sm53_lle ${XSPE_CORE} ${sm53_t}/llemodel.lisp ${XSPE_SM53} ${sm53_t}/lle.lisp)
xspe_eval_test(sm53_prog ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/prog.lisp ${sm53_t}/run.lisp)
xspe_lower_test(sm53 ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/prog.lisp)
xspe_eval_test(sm53_fp ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/fp.lisp ${sm53_t}/fprun.lisp)
xspe_lower_run(lower_sm53fp sm53fp ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/fp.lisp)
# the control flow (flow.lisp) on the warp step with reconvergence: our own programs from the assembler, each lane
# checked; evaluated and lowered to C (lower_sm53flow), with the same output
xspe_eval_test(sm53_flow ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/flow.lisp ${sm53_t}/run.lisp)
xspe_lower_run(lower_sm53flow sm53flow ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/flow.lisp)
# the assembler (asm.lisp): words against the places of Mesa's GM107 emitter, a program's layout and labels
xspe_eval_test(sm53_asm ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/asm.lisp)
# the fields the Sail does not read (tools/sailscaf/sm53.names) against Mesa's GM107 emitter and envytools'
# disassembler, field positions only (XSPE_REGEN, with checkouts of both: the maintainer's choice, step 9's Q11 (a))
set(XSPE_MESA_DIR "" CACHE PATH "a Mesa checkout, for sm53_witness and sm86_enc_nak (docs/refs.md [MESAGM107], [NAK])")
set(XSPE_ENVYTOOLS_DIR "" CACHE PATH "an envytools checkout, for sm53_witness (docs/refs.md [ENVYGM107])")
if(XSPE_REGEN AND XSPE_MESA_DIR AND XSPE_ENVYTOOLS_DIR)
    add_test(NAME sm53_witness
        COMMAND ${CMAKE_COMMAND} ${XSPE_CC_ARG} -DSRC=${sm53_t}/witness.c
            -DENC=${PROJECT_SOURCE_DIR}/src/isa/sm53/gen/enc.lisp -DMESA=${XSPE_MESA_DIR}
            -DENVY=${XSPE_ENVYTOOLS_DIR} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/sm53-witness -P ${sm53_t}/witness.cmake)
    set_tests_properties(sm53_witness PROPERTIES PASS_REGULAR_EXPRESSION "PASS")
endif()
# the texture forms' registers (tex.lisp): the core's sample and fetch defined again to tag each component
xspe_eval_test(sm53_tex ${XSPE_CORE} ${XSPE_SM53} ${sm53_t}/tex.lisp)
