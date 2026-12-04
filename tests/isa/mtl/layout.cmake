# SPDX-License-Identifier: GPL-3.0-or-later
# Lisp layout of every Metal C value struct against Clang Objective-C and <Metal/Metal.h>.
#   cmake -DCTIL=... -DCC=... -DINPUT="files" -DOUT=dir -P layout.cmake
file(MAKE_DIRECTORY "${OUT}")
execute_process(COMMAND ${CTIL} --eval ${INPUT}
    OUTPUT_FILE "${OUT}/layout.m" ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil failed (${rc}): ${err}")
endif()
execute_process(COMMAND ${CC} -x objective-c -fno-objc-arc -std=gnu11 -Wall -Wextra -Werror
        -framework Metal -framework Foundation "${OUT}/layout.m" -o "${OUT}/layout"
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling Metal layout checks failed: ${err}")
endif()
execute_process(COMMAND "${OUT}/layout" OUTPUT_VARIABLE out RESULT_VARIABLE rc)
message(STATUS "${out}")
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "Metal Lisp layouts differ from Objective-C compiler:\n${out}")
endif()
