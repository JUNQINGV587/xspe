# SPDX-License-Identifier: GPL-3.0-or-later
# Boot a real disc image in ECL, every description file compiled first.
# Prints "SKIP: ..." (the test is then skipped) when the image is absent.
# cmake -DECL=... -DDISC=<image> -DOUT=<dir> -DINPUT="a;b" -P disc.cmake
if(NOT EXISTS "${DISC}")
    message("SKIP: no disc image at ${DISC}")
    return()
endif()
file(MAKE_DIRECTORY ${OUT})
set(args)
foreach(f ${INPUT})
    get_filename_component(name ${f} NAME_WE)
    get_filename_component(dir ${f} DIRECTORY)
    get_filename_component(area ${dir} NAME)
    if(f MATCHES "/src/")
        list(APPEND args --eval "(load (compile-file \"${f}\" :output-file \"${OUT}/${area}_${name}.fas\"))")
    else()
        list(APPEND args --load ${f})
    endif()
endforeach()
set(ENV{LPS3_DISC} "${DISC}")
execute_process(COMMAND ${ECL} --norc -q
        --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
        --eval "(setq c::*suppress-compiler-messages* t)"
        ${args} --eval "(ext:quit 0)"
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
string(REGEX REPLACE ";;;[^\n]*\n" "" out "${out}")
message("${out}")
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${rc}): ${err}")
endif()
