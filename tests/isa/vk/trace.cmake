# SPDX-License-Identifier: GPL-3.0-or-later
# The emitter through ctil --emit, linked against a C trace of the vulkan
# resolute that tests/isa/vk/tracec.lisp writes from the registry, against the
# reference trace ECL prints: the same calls with the same struct contents.
# cmake -DCTIL=... -DECL=... -DCC=... -DRT=<resolute dir> -DVKINC=... -DLISP="files"
#       -DTRACEC=tracec.lisp -DEMIT=emit.lisp -DOUT=dir -P trace.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../../prefix.cmake)
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${CTIL} --eval ${LISP} ${TRACEC}
    OUTPUT_FILE ${OUT}/trace.c ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil (tracec) failed (${rc}): ${err}")
endif()
execute_process(COMMAND ${CTIL} --emit ${OUT}/emit.c -R unix,vulkan ${ctil_prefix} ${LISP} ${EMIT}
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil --emit failed: ${err}")
endif()
execute_process(COMMAND ${CC} -std=c99 -O2 -Wall -Wextra -Werror -Wno-unused-variable -Wno-unused-label
        -Wno-unused-parameter -Wno-unused-function -Wno-unused-but-set-variable ${cc_prefix}
        -I${RT}/common -I${RT}/unix -I${RT}/vulkan -I${VKINC}
        ${OUT}/emit.c ${OUT}/trace.c ${RT}/unix/unix.c -lm -o ${OUT}/emit
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the emitter and the trace failed: ${err}")
endif()
execute_process(COMMAND ${OUT}/emit OUTPUT_VARIABLE c_out ERROR_VARIABLE c_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "the emitter failed (${rc}): ${c_err}")
endif()
set(loads)
foreach(f ${LISP} ${EMIT})
    list(APPEND loads --load ${f})
endforeach()
execute_process(COMMAND ${ECL} --norc -q
        --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
        ${loads} --eval "(ext:quit 0)"
    OUTPUT_VARIABLE ecl_out ERROR_VARIABLE ecl_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${rc}): ${ecl_err}")
endif()
if(NOT c_out STREQUAL ecl_out)
    file(WRITE ${OUT}/emit.c.got "${c_out}")
    file(WRITE ${OUT}/emit.ecl.got "${ecl_out}")
    message(FATAL_ERROR "the C trace and ECL's disagree; see ${OUT}/emit.*.got")
endif()
