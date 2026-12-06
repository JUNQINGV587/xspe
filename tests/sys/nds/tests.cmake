# SPDX-License-Identifier: GPL-3.0-or-later
# The DS machine (src/sys/nds) as a program, on a card image the user has (never in git): gamerun_nds_game boots it
# and runs FRAMES frames with no presenter (game.cmake), printing only the run's own summary lines.
include(${PROJECT_SOURCE_DIR}/tests/input.cmake)
if(XSPE_MACHINE STREQUAL "nds")
    xspe_test_input(XSPE_TEST_NDS_GAME FILEPATH "a DS card image (.nds) for the game run gamerun_nds_game" gamerun_nds_game)
endif()
if(XSPE_MACHINE STREQUAL "nds" AND TARGET ${XSPE_PREFIX} AND XSPE_TEST_NDS_GAME_GIVEN
        AND NOT XSPE_PLATFORM STREQUAL "dos")
    add_custom_target(gamerun_nds_game
        COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}> "-DGAME=${XSPE_TEST_NDS_GAME}" -DFRAMES=60
            -P ${CMAKE_CURRENT_LIST_DIR}/game.cmake
        DEPENDS ${XSPE_PREFIX} USES_TERMINAL VERBATIM)
endif()
# The display's glue as the board drives it (src/sys/nds/gpu.lisp, with
# boardfix.lisp standing in for the board's package and accessors, so no
# machine build is needed): engine A and B's lines, the 3D picture as BG0,
# POWCNT1's screen swap, GXFIFO's IRQ, the frame of both screens.
set(nds_t ${CMAKE_CURRENT_LIST_DIR})
set(nds_gpu_board ${XSPE_CORE} ${XSPE_LIB} ${XSPE_NDSGX} ${XSPE_NDS2D} ${nds_t}/boardfix.lisp
    ${PROJECT_SOURCE_DIR}/src/sys/nds/gpu.lisp ${nds_t}/gpuboard.lisp)
xspe_eval_test(nds_gpu_board ${nds_gpu_board} ${nds_t}/runboard.lisp)
xspe_lower_test(nds_gpu_board ${nds_gpu_board})
# The board on a program of its own (boot.lisp, in a build of the DS: XSPE_MACHINE=nds), no card image:
# the direct boot's MAC address, the IPC send FIFO's bits, its interrupt and the ARM7's latency.
if(XSPE_MACHINE STREQUAL "nds")
    set(nds_boot ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${XSPE_A32} ${XSPE_NDSGX} ${XSPE_NDS2D} ${XSPE_GBADS}
        ${XSPE_NDS} ${XSPE_BIOS} ${XSPE_ARM7} ${nds_t}/boot.lisp)
    xspe_eval_test(nds_boot ${nds_boot} ${nds_t}/runboot.lisp)
    xspe_lower_test(nds_boot ${nds_boot})
    # The HLE ARM7 on requests of its own (arm7.lisp): the sound commands' numbering by SDK build, power request 61h.
    set(nds_arm7 ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${XSPE_A32} ${XSPE_NDSGX} ${XSPE_NDS2D} ${XSPE_GBADS}
        ${XSPE_NDS} ${XSPE_BIOS} ${XSPE_ARM7} ${nds_t}/arm7.lisp)
    xspe_eval_test(nds_arm7 ${nds_arm7} ${nds_t}/runarm7.lisp)
    xspe_lower_test(nds_arm7 ${nds_arm7})
endif()
