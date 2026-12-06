# SPDX-License-Identifier: GPL-3.0-or-later
# The NES machine (src/sys/nes), in a build of it (XSPE_MACHINE=nes: the 2A03's bus cycles go through the
# machine's memory map, src/isa/m6502/bus.lisp): the hardware on hand-made cases, the bus's cycles made straight
# from the test (nes_dev: the map and its mirrors, the data bus, the controllers, the frame counter, VBlank and the
# $2002 race, the sprite DMA's cycles, the palette, a tile and a sprite drawn, sprite 0 hit at X 254), and the
# kit's options (--tv's refusals, --saves).
if(XSPE_MACHINE STREQUAL "nes")
    set(nes_t ${CMAKE_CURRENT_LIST_DIR})
    set(nes_lisp ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${XSPE_M6502} ${XSPE_NES})
    xspe_eval_test(nes_dev ${nes_lisp} ${nes_t}/dev.lisp)
    # nes_tv_pal, nes_tv_other: --tv's refusals name the value given and the standard in effect (no image is read)
    add_test(NAME nes_tv_pal COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --no-gpu --deterministic --tv 2 none.nes)
    set_tests_properties(nes_tv_pal PROPERTIES PASS_REGULAR_EXPRESSION
        "run: --tv 2 \\(PAL: the 2A07 and the 2C07\\) is not described yet; the NES runs NTSC, --tv 1")
    add_test(NAME nes_tv_other COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --no-gpu --deterministic --tv 3 none.nes)
    set_tests_properties(nes_tv_other PROPERTIES PASS_REGULAR_EXPRESSION
        "run: --tv 3 is no TV standard of the NES: 1 NTSC or 2 PAL")
    # nes_saves: --saves's file written, read back and written again; an image with no battery says so (saves.py)
    find_package(Python3 COMPONENTS Interpreter QUIET)
    if(Python3_Interpreter_FOUND)
        add_test(NAME nes_saves COMMAND ${Python3_EXECUTABLE} ${nes_t}/saves.py $<TARGET_FILE:${XSPE_PREFIX}>
            ${CMAKE_CURRENT_BINARY_DIR}/nes-saves)
    endif()
endif()
