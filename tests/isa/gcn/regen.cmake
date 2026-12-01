# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/gcn/gen into the build tree and require identical files.
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${GCNGEN} --text ${TEXT} --sha256 ${SHA} --family gfx7 -o ${OUT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gcngen failed (${rc})")
endif()
foreach(f enc.lisp unread.lisp)
    execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/${f} ${REF}/${f} RESULT_VARIABLE d)
    if(NOT d EQUAL 0)
        message(FATAL_ERROR "src/isa/gcn/gen/${f} is stale: diff ${OUT}/${f} ${REF}/${f}")
    endif()
endforeach()
