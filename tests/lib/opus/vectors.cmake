# SPDX-License-Identifier: GPL-3.0-or-later
# The Opus test vectors through OPUS-DECODE (tests/lib/opus/decode.lisp), at each output rate and channel count, as
# RFC 6716 section 6 tests a decoder (run_vectors.sh of Appendix A): decode.lisp is lowered and compiled once, as
# lowcmp.cmake does it; then for each vector, rate and channel count it counts the packets whose final range is the
# encoder's, writes the PCM, and opus_compare judges the PCM against the vector's .dec and m.dec files (RFC 8251
# section 11: either set may pass). Each case is one line of the golden file: the counts, the SHA-1 of the PCM and
# the two qualities. The SHA-1s are those of the output of opus_demo of the fixed-point build of Appendix A with the
# RFC 8251 changes, on the same vectors (a check made once by hand, outside the repository).
# cmake -DCTIL=... -DCC=... -DRT=<resolute dir> -DOUT=<dir> -DNAME=... -DINPUT="a;b" -DVEC=<vector dir>
#       -DVECTORS="02;03" -DCOMPARE=<opus_compare> -DEXPECTED=<golden> [-DSRC=...] [-DBIN=...] [-DACCEPT=ON]
#       -P vectors.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../../prefix.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/../../goldcmp.cmake)
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${CTIL} --emit ${OUT}/${NAME}.c ${ctil_prefix} ${INPUT} ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil --emit failed: ${err}")
endif()
execute_process(COMMAND ${CC} -std=c99 -ffp-contract=off -O2 -Wall -Wextra -Werror -Wno-unused-variable -Wno-unused-label
        -Wno-unused-parameter -Wno-unused-function -Wno-unused-but-set-variable ${cc_prefix}
        -I${RT}/common -I${RT}/unix ${OUT}/${NAME}.c ${RT}/unix/unix.c ${RT}/unix/media.c -lm -pthread -o ${OUT}/${NAME}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the generated C failed (${rc}): ${err}${out}")
endif()
set(text "")
foreach(v ${VECTORS})
    set(bit ${VEC}/testvector${v}.bit)
    foreach(rate 8000 12000 16000 24000 48000)
        foreach(ch 1 2)
            if(ch EQUAL 2)
                set(what stereo)
                set(s -s)
            else()
                set(what mono)
                set(s)
            endif()
            execute_process(COMMAND ${OUT}/${NAME} ${bit} range ${rate} ${ch}
                OUTPUT_VARIABLE counts ERROR_VARIABLE err RESULT_VARIABLE rc)
            if(NOT rc EQUAL 0)
                message(FATAL_ERROR "testvector${v} at ${rate} Hz, ${what}: the decoder failed (${rc}): ${err}")
            endif()
            string(STRIP "${counts}" counts)
            set(pcm ${OUT}/testvector${v}-${rate}-${ch}.pcm)
            execute_process(COMMAND ${OUT}/${NAME} ${bit} pcm ${rate} ${ch}
                OUTPUT_FILE ${pcm} ERROR_VARIABLE err RESULT_VARIABLE rc)
            if(NOT rc EQUAL 0)
                message(FATAL_ERROR "testvector${v} at ${rate} Hz, ${what}: the decoder failed (${rc}): ${err}")
            endif()
            file(SHA1 ${pcm} sha1)
            set(quality "")
            foreach(dec ${v} ${v}m)
                execute_process(COMMAND ${COMPARE} ${s} -r ${rate} ${VEC}/testvector${dec}.dec ${pcm}
                    OUTPUT_VARIABLE cmp ERROR_VARIABLE cmp RESULT_VARIABLE rc)
                if(cmp MATCHES "quality metric: ([-0-9.]+) %")
                    set(q "${CMAKE_MATCH_1} %")
                else()
                    set(q "no quality (${rc})")
                endif()
                if(NOT rc EQUAL 0)
                    string(APPEND q " FAILS")
                endif()
                list(APPEND quality "${q} (testvector${dec}.dec)")
            endforeach()
            list(JOIN quality ", " quality)
            string(APPEND text "testvector${v} at ${rate} Hz, ${what}: ${counts}; PCM SHA-1 ${sha1}; quality ${quality}\n")
            file(REMOVE ${pcm})
        endforeach()
    endforeach()
endforeach()
golden_check("${text}" "${EXPECTED}")
