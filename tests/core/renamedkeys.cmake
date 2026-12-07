# SPDX-License-Identifier: GPL-3.0-or-later
# The renamed keys (cmake/renamed.cmake): an old key's value, in a tree's cache or given, configures as the new
# key with a note naming both, once (the old key leaves the cache); an old key at its default leaves with no
# note; the old and the new key given with two values are refused, naming both.
# cmake -DSRC=<source tree> -DOUT=<scratch dir> -P renamedkeys.cmake
cmake_minimum_required(VERSION 3.28)
set(proj ${SRC}/tests/core/renamedkeys)
set(failed "")
set(sst ${OUT}/sst)
file(MAKE_DIRECTORY ${sst})
# CASE: name; the old cache's lines ("" none); -D arguments; the run ok (1) or refused (0); the text wanted in the
# output; the old key the output must not name ("" none); the cache's lines wanted after (KEY:TYPE=VALUE)
macro(check name old args ok want quiet after)
    set(dir ${OUT}/${name})
    file(REMOVE_RECURSE ${dir})
    file(MAKE_DIRECTORY ${dir})
    if(NOT "${old}" STREQUAL "")
        string(REPLACE ";" "\n" lines "${old}")
        file(WRITE ${dir}/CMakeCache.txt "${lines}\n")
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -S ${proj} -B ${dir} -DXSPE_SRC=${SRC} ${args}
        OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
    set(all "${out}${err}")
    # the note is wrapped to the terminal: compared with its whitespace as one space
    string(REGEX REPLACE "[ \t\n]+" " " flat "${all}")
    string(FIND "${flat}" "${want}" at)
    if(${ok} AND NOT rc EQUAL 0)
        string(APPEND failed "\n  ${name}: configure failed (${rc}): ${all}")
    elseif(NOT ${ok} AND rc EQUAL 0)
        string(APPEND failed "\n  ${name}: configured, and should be refused: ${all}")
    elseif(at EQUAL -1)
        string(APPEND failed "\n  ${name}: no \"${want}\" in: ${all}")
    elseif(NOT "${quiet}" STREQUAL "" AND all MATCHES "${quiet}")
        string(APPEND failed "\n  ${name}: the output names ${quiet}: ${all}")
    elseif(${ok})
        file(STRINGS ${dir}/CMakeCache.txt cache REGEX "^XSPE_")
        foreach(l IN ITEMS ${after})
            if(NOT l IN_LIST cache)
                string(APPEND failed "\n  ${name}: no ${l} in the cache: ${cache}")
            endif()
        endforeach()
        foreach(l IN LISTS cache)
            if(l MATCHES "^(XSPE_SM83_SST|XSPE_SST_SM83_DIR)[:=]")
                string(APPEND failed "\n  ${name}: the old key is still in the cache: ${l}")
            endif()
        endforeach()
        # once: a second configure says nothing of the old keys
        execute_process(COMMAND ${CMAKE_COMMAND} -S ${proj} -B ${dir} -DXSPE_SRC=${SRC}
            OUTPUT_VARIABLE out2 ERROR_VARIABLE err2 RESULT_VARIABLE rc2)
        if(NOT rc2 EQUAL 0 OR "${out2}${err2}" MATCHES "XSPE_SM83_SST|XSPE_SST_SM83_DIR")
            string(APPEND failed "\n  ${name}: the second configure (${rc2}) still speaks of an old key: ${out2}${err2}")
        endif()
    endif()
    message(STATUS "${name}: done")
endmacro()

set(why "sm* names NVIDIA's ISAs, so the Game Boy's CPU is gbsm83")
check(old-on "XSPE_SM83_SST:BOOL=ON" "" 1 "XSPE_SM83_SST=ON is read as XSPE_GBSM83_SST=ON: ${why}" ""
    "XSPE_GBSM83_SST:BOOL=ON")
check(old-off "XSPE_SM83_SST:BOOL=OFF;XSPE_SST_SM83_DIR:PATH=" "" 1 "gbsm83_sst: not registered"
    "XSPE_SM83_SST|XSPE_SST_SM83_DIR" "XSPE_GBSM83_SST:BOOL=OFF;XSPE_SST_GBSM83_DIR:PATH=")
check(old-dir "XSPE_SST_SM83_DIR:PATH=${sst}" "" 1 "XSPE_SST_SM83_DIR=${sst} is read as XSPE_SST_GBSM83_DIR=${sst}"
    "" "XSPE_SST_GBSM83_DIR:PATH=${sst}")
check(given "" "-DXSPE_SM83_SST=ON" 1 "XSPE_SM83_SST=ON is read as XSPE_GBSM83_SST=ON" "" "XSPE_GBSM83_SST:BOOL=ON")
check(clash "XSPE_SM83_SST:BOOL=ON" "-DXSPE_GBSM83_SST=OFF" 0
    "XSPE_SM83_SST=ON is the old name of XSPE_GBSM83_SST (${why}), and XSPE_GBSM83_SST=OFF is given too" "" "")
check(agree "XSPE_SM83_SST:BOOL=ON" "-DXSPE_GBSM83_SST=ON" 1 "XSPE_SM83_SST=ON is read as XSPE_GBSM83_SST=ON" ""
    "XSPE_GBSM83_SST:BOOL=ON")
check(new-only "XSPE_SM83_SST:BOOL=OFF" "-DXSPE_GBSM83_SST=ON" 1 "gbsm83_sst: not registered" "XSPE_SM83_SST"
    "XSPE_GBSM83_SST:BOOL=ON")
if(failed)
    message(FATAL_ERROR "the renamed keys:${failed}")
endif()
message(STATUS "the renamed keys: every case as wanted")
