# SPDX-License-Identifier: GPL-3.0-or-later
# The GameCube DSP (src/isa/gcdsp): the encodings and the decoders, the semantics on sample values,
# the flags against the manual's table, a program run by the interpreter (evaluated and lowered to C),
# and gen/ against a fresh run of gcdspgen.
set(gcdsp_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(gcdsp_enc ${XSPE_CORE} ${XSPE_GCDSP} ${gcdsp_t}/enc.lisp)
xspe_eval_test(gcdsp_sem ${XSPE_CORE} ${XSPE_GCDSP} ${gcdsp_t}/sem.lisp)
xspe_eval_test(gcdsp_flags ${XSPE_CORE} ${XSPE_GCDSP} ${gcdsp_t}/flags.lisp)
xspe_eval_test(gcdsp_prog ${XSPE_CORE} ${XSPE_GCDSP} ${gcdsp_t}/prog.lisp ${gcdsp_t}/run.lisp)
xspe_lower_test(gcdsp ${XSPE_CORE} ${XSPE_GCDSP} ${gcdsp_t}/prog.lisp)

# the committed src/isa/gcdsp/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET gcdspgen)
    add_test(NAME gcdsp_regen
        COMMAND ${CMAKE_COMMAND} -DGCDSPGEN=$<TARGET_FILE:gcdspgen> -DTEX=${XSPE_GCDSP_TEX}
            -DSHA=${XSPE_GCDSP_SHA256} "-DVERSION=${XSPE_GCDSP_VERSION}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/gcdsp_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/gcdsp/gen/opcodes.lisp
            -P ${gcdsp_t}/regen.cmake)
endif()
