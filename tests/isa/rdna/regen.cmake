# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/rdna/gen (gcngen --family gfx10) into the build tree and require identical files.
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${GCNGEN} --text ${TEXT} --sha256 ${SHA} --family gfx10 --model rdna2 -o ${OUT}
    RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gcngen --family gfx10 failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/rdna2.lisp ${REF}/rdna2.lisp RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "src/isa/rdna/gen/rdna2.lisp is stale: diff ${OUT}/rdna2.lisp ${REF}/rdna2.lisp")
endif()
