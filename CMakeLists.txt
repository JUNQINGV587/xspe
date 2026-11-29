# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.28)
project(lisp-ps3 LANGUAGES C)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    # ctil evaluates the whole description at build time: build it optimised
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type" FORCE)
endif()

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

enable_testing()
include(cmake/deps.cmake)

# ctil (Clisp TranspILer): the build-time transpiler (Common Lisp machine description -> C99)
add_subdirectory(tools/ctil)
if(LPS3_REGEN)
    add_subdirectory(tools/spvgen)
    add_subdirectory(tools/sdmgen)
    add_subdirectory(tools/vkgen)
    set(LPS3_UCAS_DIR "" CACHE PATH "a ucas checkout, for tools/costgen (the cost models)")
    if(LPS3_UCAS_DIR)
        add_subdirectory(tools/costgen)
    endif()
endif()
add_subdirectory(tests)
