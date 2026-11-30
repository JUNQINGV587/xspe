# SPDX-License-Identifier: GPL-3.0-or-later
# The PS2 machine (src/sys/ps2): the EE kernel HLE on small programs, and
# the binary booting a disc (LPS3_TEST_PS2_DISC, skipped when absent).
set(ps2_t ${CMAKE_CURRENT_LIST_DIR})
set(ps2_files ${LPS3_CORE} ${PROJECT_SOURCE_DIR}/src/sys/ps2/bus0.lisp ${LPS3_LIB} ${LPS3_MIPS} ${LPS3_GS}
    ${LPS3_VU} ${LPS3_PRESENT} ${LPS3_PS2})
# lowered: the evaluator is too slow for programs of thousands of instructions
lps3_lower_test(ps2_kern ${ps2_files} ${ps2_t}/kern.lisp ${ps2_t}/vkstub.h ${ps2_t}/vkstub.c)

# Vib-Ripple (or another PS2 disc) in the binary, headless and deterministic:
# kitdisc.cmake checks the boot and the pictures' hashes (tests/sys/ps2/disc.txt)
set(LPS3_TEST_PS2_DISC "/tank/ps2/Vib-Ripple (Japan)/Vib-Ripple (Japan).bin" CACHE FILEPATH
    "a PS2 disc image the binary boots in test ps2_disc (skipped when absent)")
if(TARGET ${LPS3_PREFIX} AND EXISTS "${LPS3_TEST_PS2_DISC}")
    add_test(NAME ps2_disc
        COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${LPS3_PREFIX}> "-DDISC=${LPS3_TEST_PS2_DISC}"
            -DEXPECTED=${ps2_t}/disc.txt -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ps2_disc -P ${ps2_t}/kitdisc.cmake)
    set_tests_properties(ps2_disc PROPERTIES LABELS disc TIMEOUT 600)
    # further, with a pad script: the intro's 3D scene (about 200 s)
    add_test(NAME ps2_disc_3d
        COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${LPS3_PREFIX}> "-DDISC=${LPS3_TEST_PS2_DISC}"
            -DEXPECTED=${ps2_t}/disc3d.txt -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ps2_disc_3d -P ${ps2_t}/kitdisc.cmake)
    set_tests_properties(ps2_disc_3d PROPERTIES LABELS disc TIMEOUT 900)
endif()
