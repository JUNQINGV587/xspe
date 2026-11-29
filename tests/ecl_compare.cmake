# SPDX-License-Identifier: GPL-3.0-or-later
# Evaluate a file with lpc and with ECL (the reference CL); outputs must match.
# cmake -DLPC=... -DECL=... -DLISPDIR=... -DINPUT=... -P ecl_compare.cmake
execute_process(COMMAND ${LPC} --eval -L ${LISPDIR} ${INPUT}
    OUTPUT_VARIABLE lpc_out ERROR_VARIABLE lpc_err RESULT_VARIABLE lpc_rc)
execute_process(COMMAND ${ECL} --norc --shell ${INPUT}
    OUTPUT_VARIABLE ecl_out ERROR_VARIABLE ecl_err RESULT_VARIABLE ecl_rc)
if(NOT lpc_rc EQUAL 0)
    message(FATAL_ERROR "lpc failed (${lpc_rc}): ${lpc_err}")
endif()
if(NOT ecl_rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${ecl_rc}): ${ecl_err}")
endif()
if(NOT lpc_out STREQUAL ecl_out)
    get_filename_component(name ${INPUT} NAME_WE)
    file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/${name}.lpc.got "${lpc_out}")
    file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/${name}.ecl.got "${ecl_out}")
    message(FATAL_ERROR "lpc and ECL disagree; see ${name}.lpc.got / ${name}.ecl.got")
endif()
