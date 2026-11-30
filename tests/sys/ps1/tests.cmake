# SPDX-License-Identifier: GPL-3.0-or-later
# The PS1 machine (src/sys/ps1), in a build of it (LPS3_MACHINE=ps1: its
# CPU accesses go through its memory map, src/isa/mips/bus.lisp): the
# devices on hand-made cases (ps1_dev), and a real disc in the emulator
# binary (ps1_disc, label disc, LPS3_TEST_PS1_DISC's .cue, skipped when
# absent): booted by the HLE BIOS, run headless and deterministic, the
# hashes of its displayed frames against ps1_disc.out; ps1_game the same
# into the first stage with a pad script (game.pad).
if(LPS3_MACHINE STREQUAL "ps1")
    set(ps1_t ${CMAKE_CURRENT_LIST_DIR})
    lps3_eval_test(ps1_dev ${LPS3_CORE} ${LPS3_LIB} ${LPS3_MIPS} ${LPS3_PSXGPU} ${LPS3_PS1} ${ps1_t}/dev.lisp)

    set(LPS3_TEST_PS1_CUE "/tank/ps1/Vib Ribbon (Europe) (En,Fr,De,Es,It)/Vib-Ribbon (Europe) (En,Fr,De,Es,It).cue"
        CACHE FILEPATH "a PS1 disc's CUE sheet for the test ps1_disc (golden: Vib-Ribbon (Europe)'s frames)")
    if(TARGET ${LPS3_PREFIX})
        add_test(NAME ps1_disc
            COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${LPS3_PREFIX}> "-DDISC=${LPS3_TEST_PS1_CUE}"
                -DEXPECTED=${LPS3_GOLDEN_DIR}/ps1_disc.out -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ps1_disc
                -DFRAMES=1000 -DEVERY=100 ${lps3_golden_args} -P ${ps1_t}/boot.cmake)
        set_tests_properties(ps1_disc PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 600 LABELS "disc;golden")
        # into the game: the menus by a pad script, the first stage (CD-DA
        # playing, the SPU's capture buffers feeding the level generator)
        add_test(NAME ps1_game
            COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${LPS3_PREFIX}> "-DDISC=${LPS3_TEST_PS1_CUE}"
                -DEXPECTED=${LPS3_GOLDEN_DIR}/ps1_game.out -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ps1_game
                -DFRAMES=3000 -DEVERY=250 -DPAD=${ps1_t}/game.pad ${lps3_golden_args} -P ${ps1_t}/boot.cmake)
        set_tests_properties(ps1_game PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 900 LABELS "disc;golden"
            RUN_SERIAL TRUE)
    endif()
endif()
