# SPDX-License-Identifier: GPL-3.0-or-later
# Run a description through ECL (the reference) and through ctil -> C -> cc,
# and require identical output.
# cmake -DCTIL=... -DECL=... -DCC=... -DRT=<resolute dir> -DOUT=<dir> -DNAME=... -DINPUT="a;b" -P lowcmp.cmake
# INPUT entries ending in .c are compiled with the generated C, those ending
# in .h force-included into it (test-only host functions); the rest is Lisp.
include(${CMAKE_CURRENT_LIST_DIR}/prefix.cmake)
file(MAKE_DIRECTORY ${OUT})
set(ecl_args)
set(lisp)
set(extra_c)
foreach(f ${INPUT})
    if(f MATCHES "\\.c$")
        list(APPEND extra_c ${f})
    elseif(f MATCHES "\\.h$")
        list(APPEND extra_c -include ${f})
    else()
        list(APPEND lisp ${f})
        list(APPEND ecl_args --load ${f})
    endif()
endforeach()
execute_process(COMMAND ${CTIL} --emit ${OUT}/${NAME}.c ${ctil_prefix} ${lisp}
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil --emit failed: ${err}")
endif()
execute_process(COMMAND ${CC} -std=c99 -O2 -Wall -Wextra -Werror -Wno-unused-variable -Wno-unused-label
        -Wno-unused-parameter -Wno-unused-function -Wno-unused-but-set-variable ${cc_prefix}
        -I${RT}/common -I${RT}/unix ${OUT}/${NAME}.c ${RT}/unix/unix.c ${extra_c} -lm -o ${OUT}/${NAME}
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the generated C failed: ${err}")
endif()
execute_process(COMMAND ${OUT}/${NAME} OUTPUT_VARIABLE c_out ERROR_VARIABLE c_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "generated program failed (${rc}): ${c_err}")
endif()
execute_process(COMMAND ${ECL} --norc -q
        --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
        ${ecl_args} --eval "(ext:quit 0)"
    OUTPUT_VARIABLE ecl_out ERROR_VARIABLE ecl_err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${rc}): ${ecl_err}")
endif()
if(NOT c_out STREQUAL ecl_out)
    file(WRITE ${OUT}/${NAME}.c.got "${c_out}")
    file(WRITE ${OUT}/${NAME}.ecl.got "${ecl_out}")
    message(FATAL_ERROR "generated C and ECL disagree; see ${OUT}/${NAME}.*.got")
endif()
