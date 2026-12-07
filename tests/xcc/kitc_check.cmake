# SPDX-License-Identifier: GPL-3.0-or-later
# xcc -k on the C that ctil wrote for this tree's kit (kit.c), with the kit's
# include directories: every function lowers, or the test fails with what xcc
# refused. The names no file defines (the resolute's functions and objects,
# and the C library's) are said, one a line, for the host's carve-out.
# cmake -DXCC=... -DKITC=kit.c -DINC="dir|dir|..." -DLIMIT=SECONDS -P kitc_check.cmake
string(REPLACE "|" ";" dirs "${INC}")
set(args)
foreach(d ${dirs})
    list(APPEND args -I ${d})
endforeach()
execute_process(COMMAND ${XCC} -k --bitcode ${args} ${KITC}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc TIMEOUT ${LIMIT})
string(REGEX MATCH "([0-9]+) of ([0-9]+) functions lowered, ([0-9]+) names undefined\n?$" sum "${err}")
if(NOT sum)
    message(FATAL_ERROR "xcc -k stopped on ${KITC} (${rc}, the limit is ${LIMIT} s):\n${out}${err}")
endif()
if(NOT CMAKE_MATCH_1 EQUAL CMAKE_MATCH_2 OR err MATCHES "not lowered")
    message(FATAL_ERROR "xcc -k lowers ${CMAKE_MATCH_1} of the ${CMAKE_MATCH_2} functions of ${KITC}:\n${err}")
endif()
message("${err}")
