# SPDX-License-Identifier: GPL-3.0-or-later
# The Game Boy Advance (src/sys/gba), in a build of it (XSPE_MACHINE=gba): the emulator binary on cartridges made
# from this directory's assembly (mkrom.cmake: llvm-mc and llvm-objcopy; no game content):
# - gba_boot: boot.s from where the BIOS's boot ends, 10 frames: what it leaves at 03000000h (--peek): the BIOS
#   read from outside it after the boot (E129F000h), in the interrupt's handler (E25EF004h) and after a SWI
#   (E3A02004h); the open bus of a read of 01000000h, the word at pc + 8 (DEADBEEFh); three vertical blanks taken
#   by the HLE BIOS's interrupt entry and waited for by VBlankIntrWait from Thumb; a sum in Thumb (13BAh); a byte
#   to the palette in both halves (7F7Fh), one to the OAM lost (1234h); the end (600D600Dh).
# Without llvm-mc or llvm-objcopy they are not added.
if(NOT XSPE_MACHINE STREQUAL "gba" OR NOT TARGET ${XSPE_PREFIX})
    return()
endif()
set(gba_t ${CMAKE_CURRENT_LIST_DIR})
find_program(XSPE_LLVM_MC llvm-mc)
find_program(XSPE_LLVM_OBJCOPY llvm-objcopy)
if(NOT XSPE_LLVM_MC OR NOT XSPE_LLVM_OBJCOPY)
    message(STATUS "gba_boot: not registered, it needs llvm-mc and llvm-objcopy")
    return()
endif()
set(gba_out ${CMAKE_CURRENT_BINARY_DIR}/gba)
add_test(NAME gba_roms
    COMMAND ${CMAKE_COMMAND} -DMC=${XSPE_LLVM_MC} -DOBJCOPY=${XSPE_LLVM_OBJCOPY} -DSRC=${gba_t} -DOUT=${gba_out}
        "-DROMS=boot" -P ${gba_t}/mkrom.cmake)
set_tests_properties(gba_roms PROPERTIES FIXTURES_SETUP gba_rom)
add_test(NAME gba_boot COMMAND $<TARGET_FILE:${XSPE_PREFIX}> --headless --no-gpu --deterministic --frames 10
    --peek 0x03000000 ${gba_out}/boot.gba)
set_tests_properties(gba_boot PROPERTIES FIXTURES_REQUIRED gba_rom
    PASS_REGULAR_EXPRESSION "cart: \"XSPEBOOTTEST\" code XSPE maker 01 version 0, 460 bytes.*SWIs 3, IRQs 3.*peek 03000000 E129F000\npeek 03000004 DEADBEEF\npeek 03000008 E25EF004\npeek 0300000C E3A02004\npeek 03000010 00000003\npeek 03000014 000013BA\npeek 03000018 00007F7F\npeek 0300001C 00001234\npeek 03000020 600D600D")
