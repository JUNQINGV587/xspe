# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/voodoo/gen into the build tree and require identical files.
# cmake -DVDGEN=... -DTEXTS=sst1.txt;v2.txt -DSHAS=...;... -DOUT=... -DREF=... -P regen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
set(models sst1 voodoo2)
foreach(i 0 1)
    list(GET TEXTS ${i} text)
    list(GET SHAS ${i} sha)
    list(GET models ${i} model)
    execute_process(COMMAND ${VDGEN} --text ${text} --sha256 ${sha} --model ${model} -o ${OUT} RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "vdgen ${model} failed (${rc})")
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/${model}.lisp ${REF}/${model}.lisp RESULT_VARIABLE d)
    if(NOT d EQUAL 0)
        message(FATAL_ERROR "src/isa/voodoo/gen/${model}.lisp is stale: diff ${OUT}/${model}.lisp ${REF}/${model}.lisp")
    endif()
endforeach()
