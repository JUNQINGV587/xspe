# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/r700/gen/enc.lisp into the build tree and require an identical file.
# cmake -DR7GEN=... -DPDFTOTEXT=... -DPDF=... -DSHA=... -DOUT=... -DREF=... -P regen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
set(TEXT ${OUT}/isa.txt)
execute_process(COMMAND ${PDFTOTEXT} -layout ${PDF} ${TEXT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pdftotext failed (${rc})")
endif()
execute_process(COMMAND ${R7GEN} --text ${TEXT} --sha256 ${SHA} -o ${OUT}/enc.lisp RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "r7gen failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/enc.lisp ${REF} RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "src/isa/r700/gen/enc.lisp is stale: diff ${OUT}/enc.lisp ${REF}")
endif()
