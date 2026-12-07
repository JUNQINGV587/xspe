# SPDX-License-Identifier: GPL-3.0-or-later
# check_c_compiler_flag(<flags> <var>) for tools/gui, which has no CMake modules of its own: CMakeLists.txt
# includes CMake's CheckCCompilerFlag, and the GUI's reader of the CMake language finds this one first
# (tools/gui/README.md). As CMake's: <var> is 1 when the C compiler compiles an empty program with <flags>, and
# the answer is cached.
function(check_c_compiler_flag flags var)
    if(DEFINED CACHE{${var}})
        return()
    endif()
    separate_arguments(argv UNIX_COMMAND "${flags}")
    file(WRITE ${CMAKE_BINARY_DIR}/gui/flagcheck.c "int main(void) { return 0; }\n")
    execute_process(COMMAND ${CMAKE_C_COMPILER} ${argv} -c ${CMAKE_BINARY_DIR}/gui/flagcheck.c
        -o ${CMAKE_BINARY_DIR}/gui/flagcheck.o RESULT_VARIABLE rc OUTPUT_QUIET ERROR_QUIET)
    if(rc EQUAL 0)
        set(${var} 1 CACHE INTERNAL "check_c_compiler_flag(${flags})")
    else()
        set(${var} "" CACHE INTERNAL "check_c_compiler_flag(${flags})")
    endif()
endfunction()
