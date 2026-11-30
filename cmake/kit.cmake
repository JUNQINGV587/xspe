# SPDX-License-Identifier: GPL-3.0-or-later
# The emulator binary (docs/run.md): ctil lowers the build's machine, the
# recompiler, the presenter and the machine's entry (LPS3_MAIN) to one C
# file, compiled with the unix and vulkan resolutes (and sdl3 when SDL 3 is
# installed: the window, input, audio). The target and the binary are
# named after the C prefix (LPS3_PREFIX, default kit).
include(${PROJECT_SOURCE_DIR}/src/files.cmake)
string(TOUPPER ${LPS3_PREFIX} lps3_env_prefix)
set(lps3_rt ${PROJECT_SOURCE_DIR}/tools/ctil/resolute)

find_path(LPS3_VULKAN_INCLUDE vulkan/vulkan.h)
find_library(LPS3_VULKAN_LIB vulkan)
find_path(LPS3_SDL3_INCLUDE SDL3/SDL.h)
find_library(LPS3_SDL3_LIBRARY SDL3)
option(LPS3_WITH_SDL3 "the binary opens a window, reads input and plays audio with SDL 3" ON)

if(LPS3_HOST_MISSING)
    # src/files.cmake warned what the host lacks
    message(STATUS "LPS3_HOST=${LPS3_HOST} is incomplete: the emulator binary is not built")
elseif(LPS3_VULKAN_INCLUDE AND LPS3_VULKAN_LIB)
    set(kit_c ${CMAKE_BINARY_DIR}/${LPS3_PREFIX}.c)
    set(kit_lisp ${LPS3_LISP})
    # the PPU -> x86-64 plans, searched once per change of what they depend on
    # (cmake/isplans.cmake) and loaded before the recompiler makes its emitters
    if("ppcx86" IN_LIST lps3_isel_host_pairs)
        set(kit_plans ${LPS3_GEN_DIR}/ppcx86pl.lisp)
        set(kit_plans_in ${LPS3_CORE} ${LPS3_PPC} ${LPS3_X86} ${LPS3_ISEL_CORE} ${LPS3_ISEL_X86} ${LPS3_ISEL_PPCX86})
        add_custom_command(OUTPUT ${kit_plans}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> "-DINPUT=${kit_plans_in}"
                -DSCRIPT=${PROJECT_SOURCE_DIR}/cmake/isplans.lisp -DOUT=${kit_plans}
                -P ${PROJECT_SOURCE_DIR}/cmake/isplans.cmake
            DEPENDS ctil ${kit_plans_in} ${PROJECT_SOURCE_DIR}/cmake/isplans.lisp ${PROJECT_SOURCE_DIR}/cmake/isplans.cmake
                ${PROJECT_SOURCE_DIR}/tools/ctil/lisp/prelude.lisp
            COMMENT "isel: the PPU -> x86-64 plans"
            VERBATIM)
        list(FIND kit_lisp ${PROJECT_SOURCE_DIR}/src/rec/package.lisp at)
        if(at LESS 0)
            message(FATAL_ERROR "kit.cmake: no src/rec/package.lisp in LPS3_LISP")
        endif()
        list(INSERT kit_lisp ${at} ${kit_plans})
    endif()
    add_custom_command(OUTPUT ${kit_c}
        COMMAND $<TARGET_FILE:ctil> --emit ${kit_c} -R unix,vulkan --prefix ${LPS3_PREFIX} ${kit_lisp} ${LPS3_MAIN}
        DEPENDS ctil vk_limits ${kit_lisp} ${LPS3_MAIN} ${PROJECT_SOURCE_DIR}/tools/ctil/lisp/prelude.lisp
        COMMENT "ctil: the ${LPS3_MACHINE} machine to C"
        VERBATIM)
    add_executable(${LPS3_PREFIX} ${kit_c} ${lps3_rt}/unix/unix.c ${lps3_rt}/vulkan/vulkan.c
        ${lps3_rt}/vulkan/present.c)
    # the generated C: functions and variables it does not use are normal
    set_source_files_properties(${kit_c} PROPERTIES COMPILE_OPTIONS
        "-Wno-unused-variable;-Wno-unused-label;-Wno-unused-parameter;-Wno-unused-function;-Wno-unused-but-set-variable")
    target_compile_definitions(${LPS3_PREFIX} PRIVATE CTIL_PREFIX=${LPS3_PREFIX}
        "CTIL_ENV_PREFIX=\"${lps3_env_prefix}_\"")
    target_include_directories(${LPS3_PREFIX} PRIVATE ${lps3_rt}/common ${lps3_rt}/unix ${lps3_rt}/vulkan
        ${LPS3_GEN_DIR} ${LPS3_VULKAN_INCLUDE})
    # LPS3_NATIVE_CFLAGS come with add_compile_options (a build is for the system it is made on)
    target_compile_options(${LPS3_PREFIX} PRIVATE -O2 -Wall -Wextra)
    if(LPS3_VK_LIMITS STREQUAL "device")
        # the GPU the build's limits come from is the one the binary opens
        target_compile_definitions(${LPS3_PREFIX} PRIVATE CTIL_VK_GPU=${LPS3_VK_GPU})
    endif()
    add_dependencies(${LPS3_PREFIX} vk_limits)
    target_link_libraries(${LPS3_PREFIX} PRIVATE ${LPS3_VULKAN_LIB} m)
    if(LPS3_WITH_SDL3 AND LPS3_SDL3_INCLUDE AND LPS3_SDL3_LIBRARY)
        target_sources(${LPS3_PREFIX} PRIVATE ${lps3_rt}/sdl3/sdl3.c)
        target_compile_definitions(${LPS3_PREFIX} PRIVATE CTIL_HAVE_SDL3)
        target_include_directories(${LPS3_PREFIX} PRIVATE ${lps3_rt}/sdl3 ${LPS3_SDL3_INCLUDE})
        target_link_libraries(${LPS3_PREFIX} PRIVATE ${LPS3_SDL3_LIBRARY})
    endif()
else()
    message(STATUS "no Vulkan headers or loader: the emulator binary is not built")
endif()
