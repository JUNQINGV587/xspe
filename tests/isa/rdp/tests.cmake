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

# What the description does not do: each gap met by its own list, counted
# and said one time (rdp_gaps, lower_rdp_gaps).
xspe_eval_test(rdp_gaps ${XSPE_CORE} ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp ${rdp_t}/gaps.lisp
    ${rdp_t}/run.lisp)
xspe_lower_test(rdp_gaps ${XSPE_CORE} ${XSPE_RDP} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp ${rdp_t}/gaps.lisp)

# The RDP's pair with the Voodoo2 (src/isel/rdpvd.lisp) in an hle build: draw.lisp's lists drawn
# by the pair into the reference Voodoo and by the rasteriser, compared, with the pair's counts
# of what it mapped, approximated and refused (vd_rdp).
if("voodoo" IN_LIST XSPE_ISAS)
    xspe_eval_test(vd_rdp ${XSPE_CORE} ${rdp_t}/hlebuild.lisp ${XSPE_RDP} ${XSPE_VOODOO}
        ${PROJECT_SOURCE_DIR}/src/isel/package.lisp ${PROJECT_SOURCE_DIR}/src/isel/prove.lisp
        ${PROJECT_SOURCE_DIR}/src/isel/vd.lisp ${PROJECT_SOURCE_DIR}/src/isel/rdpvd.lisp
        ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp ${PROJECT_SOURCE_DIR}/tests/isel/rdpvd.lisp)
    set_tests_properties(vd_rdp PROPERTIES TIMEOUT 600)
endif()
