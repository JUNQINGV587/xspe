# SPDX-License-Identifier: GPL-3.0-or-later
# The machine description's files in load order. Each area lists its own
# files in <area>/files.cmake (appending to LPS3_LISP); core comes first.
set(LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/core/types.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/bits.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/float.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/vec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/host.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/console.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/isa.lisp)
set(LPS3_CORE ${LPS3_LISP})
foreach(area ppu spu spirv x86 hle)
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${area}/files.cmake)
        include(${CMAKE_CURRENT_LIST_DIR}/${area}/files.cmake)
    endif()
endforeach()
