# SPDX-License-Identifier: GPL-3.0-or-later
# One run of the WebAssembly machine's kit (tests/sys/wasm/tests.cmake): its output and error text against a
# regex, its exit status against RC (a number, or "fault": any but 0).
# cmake "-DKIT=kit;options" "-DARGS=args" -DWANT=<regex> -DRC=<status> -P kit.cmake
cmake_minimum_required(VERSION 3.28)
execute_process(COMMAND ${KIT} ${ARGS} OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
set(text "${out}${err}")
if(RC STREQUAL "fault")
    if(rc EQUAL 0)
        message(FATAL_ERROR "the run ended with 0, a fault expected; its text:\n${text}")
    endif()
elseif(NOT rc EQUAL RC)
    message(FATAL_ERROR "the run ended with ${rc}, ${RC} expected; its text:\n${text}")
endif()
if(NOT text MATCHES "${WANT}")
    message(FATAL_ERROR "the run's text does not match ${WANT}:\n${text}")
endif()
