# SPDX-License-Identifier: GPL-3.0-or-later
# cmake -DCTIL=... -DMODE=... -DINPUT=... -DEXPECTED=... [-DACCEPT=1] -P golden.cmake
separate_arguments(mode_args UNIX_COMMAND "${MODE}")
separate_arguments(input_args UNIX_COMMAND "${INPUT}")
execute_process(COMMAND ${CTIL} ${mode_args} ${input_args}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
set(out "${out}${err}")
if(ACCEPT)
    file(WRITE "${EXPECTED}" "${out}")
    return()
endif()
file(READ "${EXPECTED}" want)
if(NOT out STREQUAL want)
    file(WRITE "${EXPECTED}.got" "${out}")
    message(FATAL_ERROR "output differs from ${EXPECTED} (got: ${EXPECTED}.got, rc=${rc})")
endif()
