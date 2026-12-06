# SPDX-License-Identifier: GPL-3.0-or-later
# The NV2A (src/isa/nv2a): the MMIO blocks, the PFIFO pusher with push buffers the tests make,
# the Kelvin methods' effects on the abstract graphics state (ctil --eval, golden output).
set(nv2a_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(nv2a_mmio ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/mmio.lisp ${nv2a_t}/run.lisp)
xspe_lower_test(nv2a_mmio ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/mmio.lisp)
xspe_eval_test(nv2a_pusher ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/pusher.lisp ${nv2a_t}/run.lisp)
xspe_lower_test(nv2a_pusher ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/pusher.lisp)
# the vertex program: the arithmetic rules of [NV2AVSH], pairing, the writes
xspe_eval_test(nv2a_vp ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/vp.lisp ${nv2a_t}/run.lisp)
xspe_lower_test(nv2a_vp ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/vp.lisp)
# the register combiners: the Kelvin words to RC-STAGE/RC-FINAL and their arithmetic
xspe_eval_test(nv2a_combine ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/combine.lisp ${nv2a_t}/run.lisp)
xspe_lower_test(nv2a_combine ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/combine.lisp)
# the fixed vertex path: the composite transform, the pass-through, the refused parts
xspe_eval_test(nv2a_ffvp ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/ffvp.lisp ${nv2a_t}/run.lisp)
xspe_lower_test(nv2a_ffvp ${XSPE_CORE} ${XSPE_NV2A} ${nv2a_t}/ffvp.lisp)
