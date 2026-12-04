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
