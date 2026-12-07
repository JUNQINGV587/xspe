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
    # the pair's table of the units' configurations, made once per build (cmake/rdpvdkeys.lisp)
    # and loaded before rdpvd.lisp, as the kit's is (cmake/kit.cmake)
    set(rdpvd_keys ${CMAKE_CURRENT_BINARY_DIR}/rdpvdkeys.lisp)
    set(rdpvd_keys_in ${XSPE_CORE} ${rdp_t}/vdbuild.lisp ${XSPE_RDP} ${XSPE_VOODOO} ${PROJECT_SOURCE_DIR}/src/isel/rdpvd.lisp)
    add_custom_command(OUTPUT ${rdpvd_keys}
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> "-DINPUT=${rdpvd_keys_in}"
            -DSCRIPT=${PROJECT_SOURCE_DIR}/cmake/rdpvdkeys.lisp -DOUT=${rdpvd_keys}
            ${xspe_isplans_cache} -P ${PROJECT_SOURCE_DIR}/cmake/isplans.cmake
        DEPENDS ctil ${rdpvd_keys_in} ${PROJECT_SOURCE_DIR}/cmake/rdpvdkeys.lisp ${PROJECT_SOURCE_DIR}/cmake/isplans.cmake
        COMMENT "isel: the Voodoo2 pair's table of the units, for the tests"
        VERBATIM)
    add_custom_target(rdpvd_keys ALL DEPENDS ${rdpvd_keys})
    set(rdpvd_in ${XSPE_CORE} ${rdp_t}/vdbuild.lisp ${XSPE_RDP} ${XSPE_VOODOO} ${rdpvd_keys}
        ${PROJECT_SOURCE_DIR}/src/isel/rdpvd.lisp)
    # the pair lowered: the draw cases through it, the C against the evaluator
    set(vd_rt ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/voodoo)
    xspe_eval_test(vd_rdp_low ${rdpvd_in} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp
        ${PROJECT_SOURCE_DIR}/tests/isel/rdpvdlow.lisp ${rdp_t}/run.lisp)
    xspe_lower_test(vd_rdp ${rdpvd_in} ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp
        ${PROJECT_SOURCE_DIR}/tests/isel/rdpvdlow.lisp ${vd_rt}/voodoo.h ${vd_rt}/voodoo.c)
    xspe_eval_test(vd_rdp ${XSPE_CORE} ${rdp_t}/vdbuild.lisp ${XSPE_RDP} ${XSPE_VOODOO} ${rdpvd_keys}
        ${PROJECT_SOURCE_DIR}/src/isel/rdpvd.lisp
        ${rdp_t}/asm.lisp ${rdp_t}/draw.lisp ${PROJECT_SOURCE_DIR}/tests/isel/rdpvd.lisp)
    set_tests_properties(vd_rdp PROPERTIES TIMEOUT 600)
endif()
