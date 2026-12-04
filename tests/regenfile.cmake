# SPDX-License-Identifier: GPL-3.0-or-later
# Run a generator into the build tree and require the committed file it makes (REF) to be identical: the tables made
# from another project's sources (cmake/horizon.cmake, cmake/vita.cmake), checked with XSPE_REGEN.
# cmake "-DCMD=generator;args...;@OUT@;..." -DOUT=<file> -DREF=<committed file> -P regenfile.cmake
# (@OUT@ in CMD stands for OUT)
cmake_minimum_required(VERSION 3.28)
foreach(v CMD OUT REF)
    if(NOT DEFINED ${v})
        message(FATAL_ERROR "regenfile.cmake: -D${v}=... is required")
    endif()
endforeach()
get_filename_component(dir ${OUT} DIRECTORY)
file(REMOVE_RECURSE ${dir})
file(MAKE_DIRECTORY ${dir})
string(REPLACE "@OUT@" "${OUT}" cmd "${CMD}")
execute_process(COMMAND ${cmd} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "the generator failed (${rc}): ${cmd}")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT} ${REF} RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "${REF} is stale: diff ${OUT} ${REF}")
endif()
