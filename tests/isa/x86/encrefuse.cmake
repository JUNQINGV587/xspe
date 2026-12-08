# SPDX-License-Identifier: GPL-3.0-or-later
# x86-emit lowered and run given a value its form cannot encode (encrefusel.lisp): the program must fail, and
# what it printed must hold the refusal, naming the register, the encoding and the form, after what it emitted
# before it. A run that goes on, or ends otherwise, fails the test, its output said.
# cmake -DCTIL=... -DCC=... -DRT=<resolute dir> -DOUT=<dir> -DINPUT="a;b" -P encrefuse.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../../prefix.cmake)
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${CTIL} --emit ${OUT}/encrefusel.c ${ctil_prefix} ${INPUT} ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil --emit failed: ${err}")
endif()
execute_process(COMMAND ${CC} -std=c99 -ffp-contract=off -O2 -Wall -Wextra -Werror -Wno-unused-variable
        -Wno-unused-label -Wno-unused-parameter -Wno-unused-function -Wno-unused-but-set-variable ${cc_prefix}
        -I${RT}/common -I${RT}/unix ${OUT}/encrefusel.c ${RT}/unix/unix.c ${RT}/unix/media.c -lm -pthread
        -o ${OUT}/encrefusel
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the generated C failed (${rc}): ${err}${out}")
endif()
execute_process(COMMAND ${OUT}/encrefusel OUTPUT_VARIABLE c_out ERROR_VARIABLE c_err RESULT_VARIABLE rc)
set(want "vpaddd xmm25, xmm18, xmm19 (EVEX): 6 bytes\nx86-emit: xmm17 cannot be encoded in VEX (4 bits: xmm0 to xmm15) as ModRM.reg: VPCMPEQD.XMM.XMM.XMM/M128\n")
if(rc EQUAL 0 OR NOT c_out STREQUAL want)
    message(FATAL_ERROR "the refusal: exit ${rc}, printed\n${c_out}${c_err}\nwhere it should fail after printing\n${want}")
endif()
message(STATUS "refused and stopped (exit ${rc}): ${c_err}")
