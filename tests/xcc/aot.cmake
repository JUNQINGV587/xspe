# SPDX-License-Identifier: GPL-3.0-or-later
# A tests/xcc program ahead of time: the image xcc --native --exe made, translated by cbcaot to an object,
# linked with the runtime (tools/cbcaot) by the build's C compiler, run; what it prints (stdout, then
# stderr) compared with the golden file its lowered run is checked against. A status other than 0 fails.
# cmake -DCBCAOT=... -DRT=libcbcaot_rt.a -DCC=... -DIMAGE=f.exe -DOUT=base -DEXPECTED=f.out -P aot.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../goldcmp.cmake)
execute_process(COMMAND ${CBCAOT} ${IMAGE} OUTPUT_FILE ${OUT}.o ERROR_VARIABLE err RESULT_VARIABLE rc TIMEOUT 120)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "cbcaot ended with ${rc} on ${IMAGE}:\n${err}")
endif()
execute_process(COMMAND ${CC} ${OUT}.o ${RT} -lm -pthread -o ${OUT}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "linking ${OUT}.o with the runtime failed (${rc}):\n${out}${err}")
endif()
execute_process(COMMAND ${OUT} OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc TIMEOUT 120)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${OUT} ended with ${rc}:\n${out}${err}")
endif()
golden_check("${out}${err}" "${EXPECTED}")
