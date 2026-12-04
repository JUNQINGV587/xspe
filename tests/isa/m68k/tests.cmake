# SPDX-License-Identifier: GPL-3.0-or-later
# The 680x0 (src/isa/m68k): semantics on sample values in every model
# (results, condition codes, exceptions and frames), and gen/ against a
# fresh run of m68kgen.
set(m68k_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(m68k_sem ${XSPE_CORE} ${XSPE_M68K} ${m68k_t}/run.lisp ${m68k_t}/sem.lisp)

# the committed src/isa/m68k/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET m68kgen)
    add_test(NAME m68k_regen
        COMMAND ${CMAKE_COMMAND} -DM68KGEN=$<TARGET_FILE:m68kgen> "-DARGS=${XSPE_M68KGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/m68kgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/m68k/gen/opcodes.lisp -P ${m68k_t}/regen.cmake)
endif()
