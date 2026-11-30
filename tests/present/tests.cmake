# SPDX-License-Identifier: GPL-3.0-or-later
# The presenter: a hand-built RSX frame through it, against the reference
# device and Vulkan (golden output), and lowered with the vulkan resolute
# on the real device (pixels of the shown frame against gpu.out).
set(present_t ${CMAKE_CURRENT_LIST_DIR})
set(present_lisp ${LPS3_CORE} ${LPS3_RSX} ${LPS3_SPIRV} ${LPS3_VK} ${LPS3_ISEL_CORE} ${LPS3_ISEL_RSXSPV} ${LPS3_PRESENT} ${LPS3_PS3})
lps3_eval_test(present_trace ${present_lisp} ${present_t}/frame.lisp ${present_t}/trace.lisp)

find_library(LPS3_VULKAN_LIB vulkan)
if(LPS3_VULKAN_INCLUDE AND LPS3_VULKAN_LIB)
    add_test(NAME present_gpu
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} ${LPS3_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DVKINC=${LPS3_VULKAN_INCLUDE} -DVKLIB=${LPS3_VULKAN_LIB}
            "-DINPUT=${present_lisp};${present_t}/frame.lisp" -DEXPECTED=${present_t}/gpu.out
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/present -P ${present_t}/gpu.cmake)
    set_tests_properties(present_gpu PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " RUN_SERIAL TRUE)
    # textures, vertex formats, render to texture, write-back (texgpu.lisp)
    add_test(NAME present_texgpu
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} ${LPS3_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DVKINC=${LPS3_VULKAN_INCLUDE} -DVKLIB=${LPS3_VULKAN_LIB}
            "-DINPUT=${present_lisp};${present_t}/texgpu.lisp" -DEXPECTED=${PROJECT_SOURCE_DIR}/tests/golden/present_texgpu.out
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/texgpu -P ${present_t}/gpu.cmake)
    set_tests_properties(present_texgpu PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " RUN_SERIAL TRUE)
    # the device layer with the SDL3 window compiles; SDL3 audio out plays
    find_path(LPS3_SDL3_INCLUDE SDL3/SDL.h)
    find_library(LPS3_SDL3_LIBRARY SDL3)
    if(LPS3_SDL3_INCLUDE AND LPS3_SDL3_LIBRARY)
        get_filename_component(sdl3_libdir ${LPS3_SDL3_LIBRARY} DIRECTORY)
        add_test(NAME present_sdl3
            COMMAND ${CMAKE_COMMAND} ${LPS3_CC_ARG} -DPREFIX=${LPS3_PREFIX} -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute
                -DVKINC=${LPS3_VULKAN_INCLUDE} -DSDLINC=${LPS3_SDL3_INCLUDE} -DSDLLIB=${sdl3_libdir}
                -DT=${present_t} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/present -P ${present_t}/sdl3.cmake)
    endif()
endif()
