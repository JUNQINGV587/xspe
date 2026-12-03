# SPDX-License-Identifier: GPL-3.0-or-later
# The N64 RDP (src/isa/rdp): command lists of our own (asm.lisp builds the
# words) drawn into RDRAM, checked against hand-derived values and the
# expectations of aether64's tests, each image hashed (rdp_draw evaluated,
# lower_rdp_draw the same lowered to C).
set(rdp_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(rdp_draw ${XSPE_CORE} ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp ${rdp_t}/run.lisp)
xspe_lower_test(rdp_draw ${XSPE_CORE} ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp)

# The same in an hle build (hlebuild.lisp first): the LLE parts left out
# (rdp_hle, lower_rdp_hle).
xspe_eval_test(rdp_hle ${XSPE_CORE} ${rdp_t}/hlebuild.lisp ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp
    ${rdp_t}/hle.lisp ${rdp_t}/run.lisp)
xspe_lower_test(rdp_hle ${XSPE_CORE} ${rdp_t}/hlebuild.lisp ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp
    ${rdp_t}/hle.lisp)
