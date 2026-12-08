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
# Both CPUs on a card of our own (card.s, card9.s, card7.s; mkcard.cmake: llvm-mc and llvm-objcopy), which has no
# SDK's module parameters, so its ARM7 program runs: the ARM9 sends a word over the IPC FIFO and the ARM7 answers it
# plus 1, reads the RTC's date (2026-01-01, a Thursday: --deterministic) and the firmware flash's JEDEC ID over SPI,
# says a line on the debug port and sends both; the ARM9 says the three words, then the ARM7 turns the power off.
if(XSPE_MACHINE STREQUAL "nds" AND TARGET ${XSPE_PREFIX})
    find_program(XSPE_LLVM_MC llvm-mc)
    find_program(XSPE_LLVM_OBJCOPY llvm-objcopy)
    if(NOT XSPE_LLVM_MC OR NOT XSPE_LLVM_OBJCOPY)
        message(STATUS "nds_arm7_card, nds_rec, nds_rec_same: not registered, they need llvm-mc and llvm-objcopy")
    else()
        set(nds_out ${CMAKE_CURRENT_BINARY_DIR}/nds)
        add_test(NAME nds_card COMMAND ${CMAKE_COMMAND} -DMC=${XSPE_LLVM_MC} -DOBJCOPY=${XSPE_LLVM_OBJCOPY}
            -DSRC=${nds_t} -DOUT=${nds_out} -P ${nds_t}/mkcard.cmake)
        set_tests_properties(nds_card PROPERTIES FIXTURES_SETUP nds_card)
        add_test(NAME nds_arm7_card COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --headless --no-gpu --deterministic
            --frames 60 ${nds_out}/arm7.nds)
        set_tests_properties(nds_arm7_card PROPERTIES FIXTURES_REQUIRED nds_card
            PASS_REGULAR_EXPRESSION "card: 'XSPEARM7TEST' .*its own ARM7 program.*\nnds: arm7 debug: arm7: done\nnds: debug: arm9: ipc 00001235 rtc 04010126 jedec 00124020\nnds: the ARM7 turned the power off .*run: the program ended\n.*run: ARM7 instructions [0-9]+, its registers not described 0,")
        # nds_rec: rec.nds (rec9.s, rec7.s), the ARM9's code the recompiler runs a block at a time (rec9.s's
        # header lists what it checks); nds_rec_same (a build whose ARM9 is recompiled): both cards run
        # interpreted and recompiled, the same lines and state hash (tests/sys/gba/same.cmake)
        add_test(NAME nds_rec COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --headless --no-gpu --deterministic --frames 10
            --peek 0x02300000 ${nds_out}/rec.nds)
        set_tests_properties(nds_rec PROPERTIES FIXTURES_REQUIRED nds_card
            PASS_REGULAR_EXPRESSION "peek 02300000 A000001F\npeek 02300004 0000001F\npeek 02300008 00000001\npeek 0230000C 00000002\npeek 02300010 00000001\npeek 02300014 00000003\npeek 02300018 00000001\npeek 0230001C 00000002\npeek 02300020 00000096\npeek 02300024 600D600D")
        if(XSPE_MACHINE_REC_PAIRS AND NOT XSPE_MACHINE_INTERP)
            # nds_rec_links: rec.nds's ARM9 runs go on from block to block through links
            add_test(NAME nds_rec_links COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --headless --no-gpu --deterministic
                --frames 10 --log 1 --peek 0x02300000 ${nds_out}/rec.nds)
            set_tests_properties(nds_rec_links PROPERTIES FIXTURES_REQUIRED nds_card
                PASS_REGULAR_EXPRESSION "runs that went on through links [1-9][0-9]*,.*peek 02300024 600D600D")
            add_test(NAME nds_rec_same COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}>
                "-DROMS=${nds_out}/arm7.nds;${nds_out}/rec.nds" -DFRAMES=60
                -P ${PROJECT_SOURCE_DIR}/tests/sys/gba/same.cmake)
            set_tests_properties(nds_rec_same PROPERTIES FIXTURES_REQUIRED nds_card)
        endif()
    endif()
endif()
