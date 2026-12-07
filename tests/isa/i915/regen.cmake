# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/i915/gen (i915gen) into the build tree and require identical files.
# cmake -DI915GEN=... "-DARGS=..." -DOUT=... -DREF=... -P regen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${I915GEN} ${ARGS} -o ${OUT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "i915gen failed (${rc})")
endif()
foreach(f structs cmds mmio eu)
    execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/${f}.lisp ${REF}/${f}.lisp RESULT_VARIABLE d)
    if(NOT d EQUAL 0)
        message(FATAL_ERROR "src/isa/i915/gen/${f}.lisp is stale: diff ${OUT}/${f}.lisp ${REF}/${f}.lisp")
    endif()
endforeach()
