# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/rdna/gen into the build tree and require identical files: each table's families and opcodes
# from AMD's machine-readable specification (gcngen --family gfx10 --xml), RDNA 2's semantics from its guide
# (--text --sem).
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
set(files)
foreach(n 1 2)
    execute_process(COMMAND ${GCNGEN} --xml ${XML${n}} --sha256 ${XSHA${n}} --family gfx10 --model rdna${n} -o ${OUT}
        RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "gcngen --family gfx10 --xml ${XML${n}} --model rdna${n} failed (${rc})")
    endif()
    list(APPEND files fmt-rdna${n}.lisp rdna${n}.lisp)
endforeach()
execute_process(COMMAND ${GCNGEN} --text ${TEXT2} --sha256 ${SHA2} --family gfx10 --model rdna2 --sem -o ${OUT}
    RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gcngen --family gfx10 --text ${TEXT2} --model rdna2 --sem failed (${rc})")
endif()
list(APPEND files sem-rdna2.lisp unread-rdna2.lisp)
foreach(f ${files})
    execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/${f} ${REF}/${f} RESULT_VARIABLE d)
    if(NOT d EQUAL 0)
        message(FATAL_ERROR "src/isa/rdna/gen/${f} is stale: diff ${OUT}/${f} ${REF}/${f}")
    endif()
endforeach()
