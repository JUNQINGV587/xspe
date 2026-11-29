# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.28)
project(lisp-ps3 LANGUAGES C)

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
endif()
add_subdirectory(tests)
