# SPDX-License-Identifier: GPL-3.0-or-later
# The DEC Alpha family (src/isa/alpha): semantics on hand-worked values in
# every model (integer, byte, BWX, CIX, MVI, IEEE and VAX floating point,
# traps, CALL_PAL), decoding against the binutils table and words
# binutils assembled, a program evaluated and lowered to C, and gen/
# against a fresh run of alphagen.
set(alpha_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(alpha_sem ${XSPE_CORE} ${XSPE_ALPHA} ${alpha_t}/run.lisp ${alpha_t}/sem.lisp)
# every table encoding per model, and binutils' own assembled words
xspe_eval_test(alpha_enc ${XSPE_CORE} ${XSPE_ALPHA} ${alpha_t}/run.lisp ${alpha_t}/enc.lisp)
# a program assembled by alpha-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(alpha_prog ${XSPE_CORE} ${XSPE_ALPHA} ${alpha_t}/prog.lisp ${alpha_t}/main.lisp)
xspe_lower_test(alpha ${XSPE_CORE} ${XSPE_ALPHA} ${alpha_t}/prog.lisp)
# the host role: every encoder, alpha-emit32, each model's latencies and generic prices
xspe_eval_test(alpha_host ${XSPE_CORE} ${XSPE_ALPHA} ${alpha_t}/run.lisp ${alpha_t}/host.lisp)

# the committed src/isa/alpha/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET alphagen)
    add_test(NAME alpha_regen
        COMMAND ${CMAKE_COMMAND} -DALPHAGEN=$<TARGET_FILE:alphagen> "-DARGS=${XSPE_ALPHAGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/alphagen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/alpha/gen/opcodes.lisp -P ${alpha_t}/regen.cmake)
endif()
