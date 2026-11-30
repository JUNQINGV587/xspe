# SPDX-License-Identifier: GPL-3.0-or-later
# The machine description's files in load order. Each area lists its own
# files in <area>/files.cmake (appending to LPS3_LISP); core comes first.
set(LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/core/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/types.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/bits.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/float.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/vec.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/host.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/native.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/console.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/isa.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/gfx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/cost.lisp)
set(LPS3_CORE ${LPS3_LISP})
# LPS3_<AREA>: the files one area adds (tests load core + their area + its
# dependencies only, see tests/<area>/tests.cmake)
# ISAs live in src/isa/<isa>, machines in src/sys/<machine>.
foreach(area isa/ppc isa/spu isa/rsx isa/spirv isa/x86 isa/vk present sys/ps3/lv2 sys/ps3/loader isel rec)
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${area}/files.cmake)
        set(before ${LPS3_LISP})
        include(${CMAKE_CURRENT_LIST_DIR}/${area}/files.cmake)
        set(added ${LPS3_LISP})
        list(REMOVE_ITEM added ${before})
        get_filename_component(name ${area} NAME)
        string(TOUPPER ${name} AREA)
        set(LPS3_${AREA} ${added})
    endif()
endforeach()
