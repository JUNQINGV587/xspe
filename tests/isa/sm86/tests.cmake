# SPDX-License-Identifier: GPL-3.0-or-later
# SM86 (docs/a64-from-sail.md): the scaffold loads, and its encodings decode.
set(sm86_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(sm86_enc ${XSPE_CORE} ${XSPE_SM86} ${sm86_t}/enc.lisp)
# the integer, predicate and attribute semantics (int.lisp, pred.lisp, io.lisp) on sample values, the refusals, and
# the uniform guard on the lane step
xspe_eval_test(sm86_sem ${XSPE_CORE} ${XSPE_SM86} ${sm86_t}/sem.lisp)
# our own program from the assembler on two lanes, evaluated and lowered to C (lower_sm86), with the same output
xspe_eval_test(sm86_prog ${XSPE_CORE} ${XSPE_SM86} ${sm86_t}/prog.lisp ${sm86_t}/run.lisp)
xspe_lower_test(sm86 ${XSPE_CORE} ${XSPE_SM86} ${sm86_t}/prog.lisp)
# the assembler (asm.lisp): words against the places of NAK's SM70 encoder, a program's layout and labels
xspe_eval_test(sm86_asm ${XSPE_CORE} ${XSPE_SM86} ${sm86_t}/asm.lisp)
