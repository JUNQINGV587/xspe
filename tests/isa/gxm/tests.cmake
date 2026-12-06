# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's GPU (src/isa/gxm): its memory layouts, levels and format codes (ctil --eval, golden output).
set(gxm_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(gxm_layout ${XSPE_CORE} ${XSPE_LIB} ${XSPE_GXM} ${gxm_t}/layout.lisp)
# SceGxm's commands (src/isa/gxm/cmd.lisp) inverted by the planner (plan.lisp): calls for abstract states,
# run again on a fresh state, each want checked
xspe_eval_test(gxm_plan ${XSPE_CORE} ${XSPE_LIB} ${XSPE_GXM} ${XSPE_GXM_PLAN} ${gxm_t}/plan.lisp)
# the reference SGX (src/isa/gxm/ref.lisp) with planned calls (DEFINE-GXM-CALLS) and USSE programs covered
# by the host layer, in a build model whose GPU host is the SGX (sgxbuild.lisp): pixels counted against
# the top-left rule, a colour against the 5-bit truncation, a scissor, a refusal
xspe_eval_test(gxm_ref ${XSPE_CORE} ${gxm_t}/sgxbuild.lisp ${XSPE_LIB} ${XSPE_USSE} ${XSPE_USSE_COST} ${XSPE_USSE_DEV}
    ${XSPE_ISEL_CORE} ${XSPE_ISEL_USSE} ${XSPE_GXM} ${XSPE_GXM_PLAN} ${XSPE_GXM_HOST} ${gxm_t}/ref.lisp)
