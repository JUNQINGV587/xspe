# SPDX-License-Identifier: GPL-3.0-or-later
# The C bitcode (src/isa/cbc): each instruction on sample values against what
# C gives for the operator (the floating ones against IEEE 754's bits), and a
# program run by the interpreter (ctil --eval, and lowered to C).
set(cbc_isa_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(cbc_sem ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/sem.lisp)
xspe_eval_test(cbc_float ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/float.lisp)
xspe_eval_test(cbc_sys ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/sys.lisp)
xspe_eval_test(cbc_atomic ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/atomic.lisp)
xspe_eval_test(cbc_prog ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/prog.lisp ${cbc_isa_t}/run.lisp)
xspe_lower_test(cbc ${XSPE_CORE} ${XSPE_CBC} ${cbc_isa_t}/prog.lisp)
