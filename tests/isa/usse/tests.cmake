# SPDX-License-Identifier: GPL-3.0-or-later
# The USSE (the PS Vita's GPU shaders, src/isa/usse): the decoder, the encodings against Vita3K's patterns, each
# instruction on values; a program evaluated and lowered; GXP programs parsed and run (ctil --eval, golden output).
set(usse_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(usse_sem ${XSPE_CORE} ${XSPE_USSE} ${usse_t}/util.lisp ${usse_t}/sem.lisp)
xspe_eval_test(usse_prog ${XSPE_CORE} ${XSPE_USSE} ${usse_t}/prog.lisp ${usse_t}/run.lisp)
xspe_lower_test(usse ${XSPE_CORE} ${XSPE_USSE} ${usse_t}/prog.lisp)
xspe_eval_test(usse_gxp ${XSPE_CORE} ${XSPE_USSE} ${usse_t}/util.lisp ${usse_t}/gxp.lisp)
