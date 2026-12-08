# SPDX-License-Identifier: GPL-3.0-or-later
# tools/emummc on a synthetic firmware (mkfw.c: made-up keys, five NCAs, an SD card image with a FAT32; nothing of a
# console's): emummc makes the SD card with its emuMMC, and mkfw reads it back on its own (run.cmake) - the
# ciphers' known answers, emummc.ini, BOOT0 and BOOT1, the GPT, BCPKG2-1 to -4, every NCA in SYSTEM's encrypted
# FAT32, the FATs of SYSTEM and USER, PRODINFO's calibration binary (CAL0: its header, CRC-16s and hashes) and
# PRODINFOF's FAT12, decrypted with BIS key 0.
if(TARGET emummc)
    add_executable(emummc_mkfw ${CMAKE_CURRENT_LIST_DIR}/mkfw.c)
    target_link_libraries(emummc_mkfw PRIVATE emummc_lib)
    add_test(NAME tools_emummc
        COMMAND ${CMAKE_COMMAND} -DMKFW=$<TARGET_FILE:emummc_mkfw> -DEMUMMC=$<TARGET_FILE:emummc>
            -DDIR=${CMAKE_CURRENT_BINARY_DIR}/emummc -P ${CMAKE_CURRENT_LIST_DIR}/run.cmake)
    set_tests_properties(tools_emummc PROPERTIES PASS_REGULAR_EXPRESSION "^PASS|\nPASS")
endif()
