# SPDX-License-Identifier: GPL-3.0-or-later
# Compile the description's files with ECL once (each loaded before the next
# is compiled) into OUT/<area>_<name>.fas, for the auto_* tests to load.
# cmake -DECL=... -DOUT=<dir> -DINPUT="a;b" -P fasl.cmake
file(MAKE_DIRECTORY ${OUT})
# up to date when no input is newer than the stamp of the last compile
if(EXISTS ${OUT}/stamp)
    set(stale OFF)
    foreach(f ${INPUT})
        if(${f} IS_NEWER_THAN ${OUT}/stamp)
            set(stale ON)
        endif()
    endforeach()
    if(NOT stale)
        message("up to date")
        return()
    endif()
endif()
file(REMOVE ${OUT}/stamp)
# stamped with the time the compile starts: a file edited meanwhile is stale
file(TOUCH ${OUT}/stamp.new)
set(args)
foreach(f ${INPUT})
    get_filename_component(name ${f} NAME_WE)
    get_filename_component(dir ${f} DIRECTORY)
    get_filename_component(area ${dir} NAME)
    list(APPEND args --eval "(load (compile-file \"${f}\" :output-file \"${OUT}/${area}_${name}.fas\"))")
endforeach()
execute_process(COMMAND ${ECL} --norc -q
        --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
        --eval "(setq c::*suppress-compiler-messages* t)"
        ${args} --eval "(ext:quit 0)"
    OUTPUT_QUIET ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${rc}): ${err}")
endif()
file(RENAME ${OUT}/stamp.new ${OUT}/stamp)
