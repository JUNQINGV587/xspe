# SPDX-License-Identifier: GPL-3.0-or-later
# The SM83 (src/isa/sm83): requests, HALT, EI and the rest beyond one instruction; a program run, evaluated
# and lowered to C; gen/ against a fresh sm83gen run (REGEN mode); and SingleStepTests' cases, each
# instruction's registers, memory, cycles and every M-cycle's bus access (XSPE_SST_SM83_DIR, evaluated and
# lowered).
set(sm83_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(sm83_sem ${XSPE_CORE} ${XSPE_SM83} ${sm83_t}/sem.lisp)
xspe_eval_test(sm83_prog ${XSPE_CORE} ${XSPE_SM83} ${sm83_t}/prog.lisp ${sm83_t}/run.lisp)
xspe_lower_test(sm83 ${XSPE_CORE} ${XSPE_SM83} ${sm83_t}/prog.lisp)
if(XSPE_REGEN AND TARGET sm83gen)
    add_test(NAME sm83_regen
        COMMAND ${CMAKE_COMMAND} -DSM83GEN=$<TARGET_FILE:sm83gen> -DJSON=${XSPE_GB_OPCODES}
            -DSHA=${XSPE_GB_OPCODES_SHA256} "-DVERSION=${XSPE_GB_OPCODES_VERSION}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/sm83_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/sm83/gen/opcodes.lisp
            -P ${sm83_t}/regen.cmake)
endif()
include(${PROJECT_SOURCE_DIR}/tests/input.cmake)
xspe_test_input(XSPE_SST_SM83_DIR PATH "a SingleStepTests/sm83 checkout (XSPE_SM83_SST=ON fetches it)" sm83_sst)
if(XSPE_SST_SM83_DIR_GIVEN)
    if(NOT EXISTS ${XSPE_SST_SM83_DIR}/v1/00.json)
        message(FATAL_ERROR "XSPE_SST_SM83_DIR=${XSPE_SST_SM83_DIR} has no v1/00.json (the sm83_sst tests need it)")
    endif()
    set(cases ${CMAKE_CURRENT_BINARY_DIR}/sm83/sst.lisp)
    add_test(NAME sm83_sst_cases
        COMMAND ${CMAKE_COMMAND} -DCC=${CMAKE_C_COMPILER} -DSST=${sm83_t}/sst.c -DDIR=${XSPE_SST_SM83_DIR}/v1 -DN=4
            -DSTRIDE=97 -DOUT=${cases} -P ${sm83_t}/sstcases.cmake)
    set_tests_properties(sm83_sst_cases PROPERTIES FIXTURES_SETUP sm83_sst)
    xspe_eval_test(sm83_sst ${XSPE_CORE} ${XSPE_SM83} ${cases} ${sm83_t}/sstdiff.lisp ${sm83_t}/run.lisp)
    xspe_lower_test(sm83_sst ${XSPE_CORE} ${XSPE_SM83} ${cases} ${sm83_t}/sstdiff.lisp)
    set_tests_properties(sm83_sst lower_sm83_sst PROPERTIES FIXTURES_REQUIRED sm83_sst)
endif()
