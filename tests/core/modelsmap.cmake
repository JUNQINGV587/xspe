# SPDX-License-Identifier: GPL-3.0-or-later
# A build's models of a family (cmake/models.cmake): the old one-model key in a tree's cache (XSPE_A32_MODEL's
# kind) configures to the list with its model first, in place of the machine's first, the machine's later models
# kept, with a note naming the values, once (the old key leaves the cache); a model that is not there is refused,
# naming the models there.
# cmake -DSRC=<source tree> -DOUT=<scratch dir> -P modelsmap.cmake
cmake_minimum_required(VERSION 3.28)
set(proj ${SRC}/tests/core/modelsmap)
set(failed "")
# CASE: name; the old cache's XSPE_DUO_MODEL ("" none); the machine's default list; -D arguments; the run ok (1)
# or refused (0); the output wanted; the cache's XSPE_DUO_MODELS after
macro(check name old default args ok want list)
    set(dir ${OUT}/${name})
    file(REMOVE_RECURSE ${dir})
    file(MAKE_DIRECTORY ${dir})
    if(NOT "${old}" STREQUAL "")
        file(WRITE ${dir}/CMakeCache.txt "//the build's duo model\nXSPE_DUO_MODEL:STRING=${old}\n")
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -S ${proj} -B ${dir} -DXSPE_SRC=${SRC} "-DDEFAULT=${default}" ${args}
        OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
    set(said "${out}${err}")
    string(REGEX REPLACE "[ \t\n]+" " " flat "${said}")
    if(${ok} AND NOT rc EQUAL 0)
        string(APPEND failed "\n  ${name}: configure failed (${rc}): ${said}")
    elseif(NOT ${ok} AND rc EQUAL 0)
        string(APPEND failed "\n  ${name}: configured, and should be refused: ${said}")
    elseif(NOT flat MATCHES "${want}")
        string(APPEND failed "\n  ${name}: no \"${want}\" in: ${said}")
    elseif(${ok})
        file(STRINGS ${dir}/CMakeCache.txt cache)
        set(got "")
        set(got_old "")
        foreach(l IN LISTS cache)
            if(l MATCHES "^XSPE_DUO_MODELS:[A-Z]+=(.*)$")
                set(got "${CMAKE_MATCH_1}")
            elseif(l MATCHES "^XSPE_DUO_MODEL:")
                set(got_old "${l}")
            endif()
        endforeach()
        if(NOT got STREQUAL "${list}" OR NOT got_old STREQUAL "")
            string(APPEND failed "\n  ${name}: the cache has XSPE_DUO_MODELS \"${got}\" (not \"${list}\"), old key \"${got_old}\"")
        endif()
        execute_process(COMMAND ${CMAKE_COMMAND} -S ${proj} -B ${dir} -DXSPE_SRC=${SRC}
            OUTPUT_VARIABLE out2 ERROR_VARIABLE err2 RESULT_VARIABLE rc2)
        if(NOT rc2 EQUAL 0 OR "${out2}${err2}" MATCHES "XSPE_DUO_MODEL=")
            string(APPEND failed "\n  ${name}: the second configure (${rc2}) still speaks of XSPE_DUO_MODEL: ${out2}${err2}")
        endif()
    endif()
    message(STATUS "${name}: done")
endmacro()

check(old-one two "one" "" 1
    "XSPE_DUO_MODEL=two, the key of a build's one duo model before XSPE_DUO_MODELS, is read as XSPE_DUO_MODELS=two [(]in place of its first, one[)]; XSPE_DUO_MODEL leaves the cache"
    "two")
check(old-pair one "one;three" "" 1 "is read as XSPE_DUO_MODELS=one three [(]in place of its first, one[)]" "one;three")
check(old-pair-other two "one;three" "" 1 "is read as XSPE_DUO_MODELS=two three [(]in place of its first, one[)]" "two;three")
check(none "" "one;three" "" 1 "models: one three" "one;three")
check(unknown "" "one" "-DXSPE_DUO_MODELS=four" 0 "XSPE_DUO_MODELS: no model four in .*/fam/model [(]there: one three two[)]" "")
if(failed)
    message(FATAL_ERROR "a family's models:${failed}")
endif()
message(STATUS "a family's models: every case as wanted")
