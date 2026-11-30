# SPDX-License-Identifier: GPL-3.0-or-later
# The PPU recompiler (src/rec): emitters against their isel plans (ctil and
# ECL), and recompiled runs against the interpreter (the C ctil emits, whose
# blocks are real x86-64, against ECL, which interprets).
set(rec_t ${CMAKE_CURRENT_LIST_DIR})
set(rec_lisp ${LPS3_CORE} ${LPS3_PPC} ${LPS3_SPU} ${LPS3_SPIRV} ${LPS3_X86} ${LPS3_ISEL} ${LPS3_REC})
lps3_ecl_test(rec_enc ${rec_lisp} ${rec_t}/enc.lisp)
if(LPS3_ECL)
    add_test(NAME rec_diff
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL} -DCC=${CMAKE_C_COMPILER}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower -DNAME=rec_diff
            "-DINPUT=${rec_lisp};${rec_t}/diff.lisp" -P ${PROJECT_SOURCE_DIR}/tests/lowcmp.cmake)
endif()

# the real disc (tests/sys/ps3/loader/tests.cmake's LPS3_TEST_DISC), compiled, both ways
if(LPS3_ECL)
    add_test(NAME rec_disc
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DCC=${CMAKE_C_COMPILER}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/disc
            "-DDISC=${LPS3_TEST_DISC}"
            "-DINPUT=${LPS3_CORE};${LPS3_LIB};${LPS3_PPC};${LPS3_SPU};${LPS3_SPIRV};${LPS3_X86};${LPS3_RSX};${LPS3_LV2};${LPS3_LOADER};${LPS3_ISEL};${LPS3_REC};${rec_t}/disc.lisp"
            -P ${rec_t}/disc.cmake)
    set_tests_properties(rec_disc PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 600)
endif()

# the speed of recompiled code against the interpreter's (prints, compares nothing with ECL)
if(LPS3_ECL)
    add_test(NAME rec_bench
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DCC=${CMAKE_C_COMPILER}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/bench
            "-DINPUT=${rec_lisp};${rec_t}/bench.lisp" -P ${rec_t}/bench.cmake)
endif()
