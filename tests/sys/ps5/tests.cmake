# SPDX-License-Identifier: GPL-3.0-or-later
# The PS5 machine (src/sys/ps5), in a build of it (XSPE_MACHINE=ps5): the
# binary loads an executable that mkps5.c writes (an ELF and SELFs with the
# PS4's and the PS5's magic, in the PS4's dynamic format and the PS5's)
# through the shared Orbis loader and runs it to its call of sceAgcInit,
# whose result is its exit code (ps5_load, load.cmake). No console's or
# game's file.
if(XSPE_MACHINE STREQUAL "ps5" AND TARGET ${XSPE_PREFIX})
    add_test(NAME ps5_load
        COMMAND ${CMAKE_COMMAND} -DCC=${CMAKE_C_COMPILER} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}>
            -DSRC=${CMAKE_CURRENT_LIST_DIR} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ps5_load
            -P ${CMAKE_CURRENT_LIST_DIR}/load.cmake)
    set_tests_properties(ps5_load PROPERTIES TIMEOUT 120)
endif()

# the kernel's virtual ranges (sceKernelReserveVirtualRange, sceKernelVirtualQuery) lowered with the unix
# resolute, in a build of the PS5 with its HLE (vrange.lisp)
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    xspe_lower_run(ps5_vrange vrange NO_ECL ${XSPE_LISP} ${CMAKE_CURRENT_LIST_DIR}/vrange.lisp)
endif()
# the system state (sceKernelGetOperationMode ...), the waits on an address and the CPU's CPUID (kstate.lisp)
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    xspe_lower_run(ps5_kstate kstate NO_ECL ${XSPE_LISP} ${CMAKE_CURRENT_LIST_DIR}/kstate.lisp)
endif()
# a game's file found whatever the case of its name (appfold.lisp), in a folder made here
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    set(ps5_fold ${CMAKE_CURRENT_BINARY_DIR}/appfold)
    file(MAKE_DIRECTORY ${ps5_fold}/Media/Modules)
    file(WRITE ${ps5_fold}/Media/Modules/Il2cppUser.prx "x")
    file(WRITE ${ps5_fold}/Media/data.bin "0123456789abcdef")
    add_test(NAME ps5_appfold
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
            "-DINPUT=${XSPE_LISP};${CMAKE_CURRENT_LIST_DIR}/appfold.lisp" -DNAME=appfold -DARGS=${ps5_fold}
            -DEXPECTED=${XSPE_GOLDEN_DIR}/ps5_appfold.out ${xspe_golden_args} -P ${PROJECT_SOURCE_DIR}/tests/lowcmp.cmake)
    set_tests_properties(ps5_appfold PROPERTIES LABELS golden)
endif()
# the C++ library's operators new and delete on the one heap (cxxnew.lisp)
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    xspe_lower_run(ps5_cxxnew cxxnew NO_ECL ${XSPE_LISP} ${CMAKE_CURRENT_LIST_DIR}/cxxnew.lisp)
endif()
# a game's file reads through libSceAmpr's command buffers and the kernel's APR (ampr.lisp), in the
# folder above
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    add_test(NAME ps5_ampr
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower
            "-DINPUT=${XSPE_LISP};${CMAKE_CURRENT_LIST_DIR}/ampr.lisp" -DNAME=ampr -DARGS=${ps5_fold}
            -DEXPECTED=${XSPE_GOLDEN_DIR}/ps5_ampr.out ${xspe_golden_args} -P ${PROJECT_SOURCE_DIR}/tests/lowcmp.cmake)
    set_tests_properties(ps5_ampr PROPERTIES LABELS golden)
endif()
# libSceAgc: init, the register defaults, packets, a shader, a frame's command buffer submitted
# and flipped (agc.lisp); the flip reaches the presenter, here the one of a build with no GPU
if(XSPE_MACHINE STREQUAL "ps5" AND XSPE_MODE STREQUAL "hle")
    xspe_lower_run(ps5_agc agc NO_ECL ${XSPE_LISP} ${CMAKE_CURRENT_LIST_DIR}/agc.lisp
        ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/vulkan/vulkan.h ${PROJECT_SOURCE_DIR}/tools/ctil/resolute/nogpu/nogpu.c)
endif()
