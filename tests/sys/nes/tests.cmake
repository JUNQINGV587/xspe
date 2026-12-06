# SPDX-License-Identifier: GPL-3.0-or-later
# The NES machine (src/sys/nes), in a build of it (XSPE_MACHINE=nes: the 2A03's bus cycles go through the
# machine's memory map, src/isa/m6502/bus.lisp): the hardware on hand-made cases, the bus's cycles made straight
# from the test (nes_dev: the map and its mirrors, the data bus, the controllers, the frame counter, VBlank and the
# $2002 race, the sprite DMA's cycles, the palette, a tile and a sprite drawn, sprite 0 hit at X 254).
if(XSPE_MACHINE STREQUAL "nes")
    set(nes_t ${CMAKE_CURRENT_LIST_DIR})
    set(nes_lisp ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${XSPE_M6502} ${XSPE_NES})
    xspe_eval_test(nes_dev ${nes_lisp} ${nes_t}/dev.lisp)
endif()
