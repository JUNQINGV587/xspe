# SPDX-License-Identifier: GPL-3.0-or-later
# The GBSM83 (src/isa/gbsm83): requests, HALT, EI and the rest beyond one instruction; a program run, evaluated
# and lowered to C; gen/ against a fresh gbsm83gen run (REGEN mode); and SingleStepTests' cases, each
# instruction's registers, memory, cycles and every M-cycle's bus access (XSPE_SST_GBSM83_DIR, evaluated and
# lowered).
set(gbsm83_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(gbsm83_sem ${XSPE_CORE} ${XSPE_GBSM83} ${gbsm83_t}/sem.lisp)
xspe_eval_test(gbsm83_prog ${XSPE_CORE} ${XSPE_GBSM83} ${gbsm83_t}/prog.lisp ${gbsm83_t}/run.lisp)
xspe_lower_test(gbsm83 ${XSPE_CORE} ${XSPE_GBSM83} ${gbsm83_t}/prog.lisp)
if(XSPE_REGEN AND TARGET gbsm83gen)
    add_test(NAME gbsm83_regen
        COMMAND ${CMAKE_COMMAND} -DGBSM83GEN=$<TARGET_FILE:gbsm83gen> -DJSON=${XSPE_GB_OPCODES}
            -DSHA=${XSPE_GB_OPCODES_SHA256} "-DVERSION=${XSPE_GB_OPCODES_VERSION}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/gbsm83_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/gbsm83/gen/opcodes.lisp
            -P ${gbsm83_t}/regen.cmake)
endif()
include(${PROJECT_SOURCE_DIR}/tests/input.cmake)
xspe_test_input(XSPE_SST_GBSM83_DIR PATH "a SingleStepTests/sm83 checkout (XSPE_GBSM83_SST=ON fetches it)" gbsm83_sst)
if(XSPE_SST_GBSM83_DIR_GIVEN)
    if(NOT EXISTS ${XSPE_SST_GBSM83_DIR}/v1/00.json)
        message(FATAL_ERROR "XSPE_SST_GBSM83_DIR=${XSPE_SST_GBSM83_DIR} has no v1/00.json (the gbsm83_sst tests need it)")
    endif()
    set(cases ${CMAKE_CURRENT_BINARY_DIR}/gbsm83/sst.lisp)
    add_test(NAME gbsm83_sst_cases
        COMMAND ${CMAKE_COMMAND} -DCC=${CMAKE_C_COMPILER} -DSST=${gbsm83_t}/sst.c -DDIR=${XSPE_SST_GBSM83_DIR}/v1 -DN=4
            -DSTRIDE=97 -DOUT=${cases} -P ${gbsm83_t}/sstcases.cmake)
    set_tests_properties(gbsm83_sst_cases PROPERTIES FIXTURES_SETUP gbsm83_sst)
    xspe_eval_test(gbsm83_sst ${XSPE_CORE} ${XSPE_GBSM83} ${cases} ${gbsm83_t}/sstdiff.lisp ${gbsm83_t}/run.lisp)
    xspe_lower_test(gbsm83_sst ${XSPE_CORE} ${XSPE_GBSM83} ${cases} ${gbsm83_t}/sstdiff.lisp)
    set_tests_properties(gbsm83_sst lower_gbsm83_sst PROPERTIES FIXTURES_REQUIRED gbsm83_sst)
endif()
