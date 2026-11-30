# SPDX-License-Identifier: GPL-3.0-or-later
# The kit's files in load order, for one build: a machine (its guest ISAs
# and its system), a CPU host and a GPU host (docs/design.md, "Guests,
# hosts and machines"). Each area lists its own files in <area>/files.cmake
# (appending to LPS3_LISP); core comes first.
set(LPS3_MACHINE ps3 CACHE STRING "the machine: src/sys/<machine>")
set(LPS3_HOST x86 CACHE STRING "the CPU host ISA: src/isa/<host>")
set(LPS3_GPU vk CACHE STRING "the GPU host: vk (Vulkan, shaders in SPIR-V)")
if(NOT EXISTS ${CMAKE_CURRENT_LIST_DIR}/sys/${LPS3_MACHINE}/machine.cmake)
    message(FATAL_ERROR "LPS3_MACHINE=${LPS3_MACHINE}: no src/sys/${LPS3_MACHINE}/machine.cmake")
endif()
if(NOT EXISTS ${CMAKE_CURRENT_LIST_DIR}/isa/${LPS3_HOST}/files.cmake)
    message(FATAL_ERROR "LPS3_HOST=${LPS3_HOST}: no src/isa/${LPS3_HOST}")
endif()
if(NOT LPS3_GPU STREQUAL "vk")
    message(FATAL_ERROR "LPS3_GPU=${LPS3_GPU}: only vk is described")
endif()
set(LPS3_GPU_ISAS spirv vk)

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
    ${CMAKE_CURRENT_LIST_DIR}/core/texfmt.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/shade.lisp
    ${CMAKE_CURRENT_LIST_DIR}/core/cost.lisp)
set(LPS3_CORE ${LPS3_LISP})

# the machine: LPS3_GUESTS (its guest ISAs, src/isa/<isa>) and
# LPS3_MACHINE_AREAS (its system, src/sys/<machine>/...)
include(${CMAKE_CURRENT_LIST_DIR}/sys/${LPS3_MACHINE}/machine.cmake)

# LPS3_<AREA>: the files one area adds (tests load core + their area + its
# dependencies only, see tests/<area>/tests.cmake). Guests and hosts are
# roles of a build: every ISA lives in src/isa/<isa>, whichever it plays.
set(lps3_areas lib)
foreach(isa ${LPS3_GUESTS} ${LPS3_HOST} ${LPS3_GPU_ISAS})
    list(APPEND lps3_areas isa/${isa})
endforeach()
list(REMOVE_DUPLICATES lps3_areas)
# isel before the presenter: the presenter runs the shader translator (isel/rsxspvt.lisp)
list(APPEND lps3_areas isel present sys/${LPS3_MACHINE} ${LPS3_MACHINE_AREAS} rec run)
foreach(area ${lps3_areas})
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

# the machine's entry for the emulator binary (src/CMakeLists.txt): loaded
# after everything else, and only by the binary
set(LPS3_MAIN ${LPS3_MACHINE_MAIN})
