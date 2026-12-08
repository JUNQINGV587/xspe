# SPDX-License-Identifier: GPL-3.0-or-later
# An image the host enters (tools/cbcaot, "Ahead of time" in tools/xcc/README.md): aotlib.c by xcc --native
# --exe with no __xcc_start, translated by cbcaot, linked with the host's side aothost.c, the runtime's
# library and a resolute whose main calls kit_main, the image's thunk; what it prints compared with EXPECTED.
# cmake -DXCC=... -DCBCAOT=... -DLIB=libcbcaot_lib.a -DRESOLUTE=libxcc_aot_resolute.a -DCC=... -DSRC=<tests/xcc>
#       -DOUT=base -DEXPECTED=f.out -P aotlib.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../goldcmp.cmake)
execute_process(COMMAND ${XCC} --native --exe ${OUT}.exe ${SRC}/aotlib.c ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "xcc --native --exe aotlib.c ended with ${rc}:\n${err}")
endif()
execute_process(COMMAND ${CBCAOT} ${OUT}.exe OUTPUT_FILE ${OUT}.o ERROR_VARIABLE err RESULT_VARIABLE rc TIMEOUT 120)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "cbcaot ended with ${rc}:\n${err}")
endif()
execute_process(COMMAND ${CC} ${SRC}/aothost.c ${OUT}.o ${LIB} ${RESOLUTE} -lm -pthread -o ${OUT}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "linking the host with ${OUT}.o failed (${rc}):\n${out}${err}")
endif()
execute_process(COMMAND ${OUT} OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc TIMEOUT 120)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${OUT} ended with ${rc}:\n${out}${err}")
endif()
golden_check("${out}${err}" "${EXPECTED}")
