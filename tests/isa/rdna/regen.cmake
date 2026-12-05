# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/rdna/gen (gcngen --family gfx10) into the build tree and require identical files.
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
foreach(n 1 2)
    execute_process(COMMAND ${GCNGEN} --text ${TEXT${n}} --sha256 ${SHA${n}} --family gfx10 --model rdna${n} -o ${OUT}
        RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "gcngen --family gfx10 --model rdna${n} failed (${rc})")
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/rdna${n}.lisp ${REF}/rdna${n}.lisp RESULT_VARIABLE d)
    if(NOT d EQUAL 0)
        message(FATAL_ERROR "src/isa/rdna/gen/rdna${n}.lisp is stale: diff ${OUT}/rdna${n}.lisp ${REF}/rdna${n}.lisp")
    endif()
endforeach()
