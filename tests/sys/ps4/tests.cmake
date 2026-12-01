# SPDX-License-Identifier: GPL-3.0-or-later
# The PS4's display and GPU (src/sys/ps4/display.lisp, gpu.lisp) without the
# Orbis area (stub.lisp): a GPU-cleared, CPU-drawn tiled buffer and a linear
# one flipped and shown offscreen on the real device (pixels against flip.out).
set(ps4_t ${CMAKE_CURRENT_LIST_DIR})
find_library(XSPE_VULKAN_LIB vulkan)
if(XSPE_VULKAN_INCLUDE AND XSPE_VULKAN_LIB AND XSPE_PRESENT)
    add_test(NAME ps4_flip
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DVKINC=${XSPE_VULKAN_INCLUDE} -DVKLIB=${XSPE_VULKAN_LIB}
            "-DINPUT=${XSPE_CORE};${XSPE_LIB};${XSPE_GCN};${XSPE_PM4};${XSPE_SPIRV};${XSPE_VK};${XSPE_PRESENT};${ps4_t}/stub.lisp;${PROJECT_SOURCE_DIR}/src/sys/ps4/display.lisp;${PROJECT_SOURCE_DIR}/src/sys/ps4/gpu.lisp;${ps4_t}/flip.lisp"
            -DEXPECTED=${ps4_t}/flip.out -DOUT=${CMAKE_CURRENT_BINARY_DIR}/flip -P ${PROJECT_SOURCE_DIR}/tests/present/gpu.cmake)
    set_tests_properties(ps4_flip PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " RUN_SERIAL TRUE)
endif()
