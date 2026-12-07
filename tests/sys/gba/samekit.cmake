# SPDX-License-Identifier: GPL-3.0-or-later
# same.cmake's kit (test cmake_same_kit): a kit that is not there, and one whose runs end with a status but 0, fail
# it naming the kit and the status, even when the two runs say the same; a kit whose runs end with 0 and say the same
# passes. The system's true and false stand for the kit (they take any arguments).
# cmake -DSRC=<source tree> -DOUT=<scratch dir> -P samekit.cmake
cmake_minimum_required(VERSION 3.28)
find_program(xs_true true)
find_program(xs_false false)
if(NOT xs_true OR NOT xs_false)
    message(FATAL_ERROR "samekit.cmake: no true or false program (true: ${xs_true}, false: ${xs_false})")
endif()
file(MAKE_DIRECTORY ${OUT})
set(failed "")
# CASE: name; the kit; the run ok (1) or failed (0); the text wanted in its output (whitespace as one space)
macro(check name kit ok want)
    execute_process(COMMAND ${CMAKE_COMMAND} -DKIT=${kit} -DROMS=${OUT}/cart.gba -DFRAMES=1
        -P ${SRC}/tests/sys/gba/same.cmake OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
    string(REGEX REPLACE "[ \t\n]+" " " flat "${out}${err}")
    string(FIND "${flat}" "${want}" at)
    if(${ok} AND NOT rc EQUAL 0)
        string(APPEND failed "\n  ${name}: same.cmake failed (${rc}): ${out}${err}")
    elseif(NOT ${ok} AND rc EQUAL 0)
        string(APPEND failed "\n  ${name}: same.cmake passed, and should fail: ${out}${err}")
    elseif(at EQUAL -1)
        string(APPEND failed "\n  ${name}: no \"${want}\" in: ${out}${err}")
    endif()
    message(STATUS "${name}: done")
endmacro()

check(missing ${OUT}/no-kit 0 "same.cmake: the kit ${OUT}/no-kit is not there")
check(failing ${xs_false} 0 "same.cmake: ${xs_false} on ${OUT}/cart.gba, interpreted (--interp), ended with 1, not 0")
check(passing ${xs_true} 1 "cart.gba: the same")
if(failed)
    message(FATAL_ERROR "same.cmake's kit:${failed}")
endif()
message(STATUS "same.cmake's kit: every case as wanted")
