# SPDX-License-Identifier: GPL-3.0-or-later
# The Game Boy machine (src/sys/gb), in a build of it (XSPE_MACHINE=gb): the hardware on hand-made cases, its bus
# driven from the test with no CPU (gb_dev: the boot ROM's end state, the timer, the controllers, the PPU, the OAM
# DMA, the buttons, the serial port, the APU, against Pan Docs' values).
if(XSPE_MACHINE STREQUAL "gb")
    set(gb_t ${CMAKE_CURRENT_LIST_DIR})
    set(gb_lisp ${XSPE_CORE} ${XSPE_LIB} ${XSPE_GBSM83} ${XSPE_PSG} ${XSPE_GB})
    xspe_eval_test(gb_dev ${gb_lisp} ${gb_t}/dev.lisp)
endif()
