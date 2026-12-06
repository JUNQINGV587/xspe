# SPDX-License-Identifier: GPL-3.0-or-later
# The R700's shader ISA (src/isa/r700): the formats and opcodes against the decoders, the decoders lowered
# to C, and (REGEN mode only) gen/ against a fresh r7gen run and every opcode value against Mesa's r600 tables.
set(r700_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(r700_enc ${XSPE_CORE} ${XSPE_R700} ${r700_t}/enc.lisp)
xspe_eval_test(r700_lower_eval ${XSPE_CORE} ${XSPE_R700} ${r700_t}/lower.lisp ${r700_t}/run.lisp)
xspe_lower_test(r700 ${XSPE_CORE} ${XSPE_R700} ${r700_t}/lower.lisp)
if(XSPE_REGEN AND TARGET r7gen)
    add_test(NAME r700_regen
        COMMAND ${CMAKE_COMMAND} -DR7GEN=$<TARGET_FILE:r7gen> -DPDFTOTEXT=${XSPE_PDFTOTEXT} -DPDF=${XSPE_R700_PDF}
            -DSHA=${XSPE_R700_SHA256} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/r700_regen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/r700/gen/enc.lisp -P ${r700_t}/regen.cmake)
endif()
if(XSPE_REGEN AND XSPE_MESA_R600_ISA)
    add_test(NAME r700_mesa
        COMMAND ${CMAKE_COMMAND} -DISA=${XSPE_MESA_R600_ISA} -DENC=${PROJECT_SOURCE_DIR}/src/isa/r700/gen/enc.lisp
            -DEXPECTED=${XSPE_GOLDEN_DIR}/r700_mesa.out ${xspe_golden_args} -P ${r700_t}/mesa.cmake)
    set_tests_properties(r700_mesa PROPERTIES LABELS golden)
endif()
