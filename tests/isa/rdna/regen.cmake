# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/rdna/gen (gcngen --family gfx10; RDNA 2's semantics with --sem) into the build tree and require
# identical files.
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
foreach(n 1 2)
    set(sem)
    set(files rdna${n}.lisp)
    if(n EQUAL 2)
        set(sem --sem)
        list(APPEND files sem-rdna2.lisp unread-rdna2.lisp)
    endif()
    execute_process(COMMAND ${GCNGEN} --text ${TEXT${n}} --sha256 ${SHA${n}} --family gfx10 --model rdna${n} ${sem}
        -o ${OUT} RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "gcngen --family gfx10 --model rdna${n} failed (${rc})")
    endif()
    foreach(f ${files})
        execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/${f} ${REF}/${f} RESULT_VARIABLE d)
        if(NOT d EQUAL 0)
            message(FATAL_ERROR "src/isa/rdna/gen/${f} is stale: diff ${OUT}/${f} ${REF}/${f}")
        endif()
    endforeach()
endforeach()
