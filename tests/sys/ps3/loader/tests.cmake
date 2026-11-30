# SPDX-License-Identifier: GPL-3.0-or-later
# The loader: crypto and inflate vectors, ISO 9660 / PARAM.SFO, SELF
# decryption of a SELF built here, ELF loading and import binding, boot.
# Each checks itself; ctil --eval prints its golden output.
set(ldr_tests ${CMAKE_CURRENT_LIST_DIR})
foreach(t crypto elf self iso)
    lps3_eval_test(loader_${t} ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${LPS3_LOADER}
        ${ldr_tests}/check.lisp ${ldr_tests}/mkelf.lisp ${ldr_tests}/${t}.lisp)
endforeach()

# The real disc, when there is one: boot it in ECL (compiled) and run until
# the first HLE function without a body. -DLPS3_TEST_DISC=<image>. ECL only,
# so under LPS3_ECL_ORACLE; rec_disc (tests/rec) boots the same disc lowered.
set(LPS3_TEST_DISC "/tank/ps3/Grand Theft Auto - San Andreas (Europe) (En,Fr,De,Es,It,Ru).iso"
    CACHE FILEPATH "a PS3 disc image the loader_disc test boots")
if(LPS3_ECL_ORACLE)
    add_test(NAME loader_disc
        COMMAND ${CMAKE_COMMAND} -DECL=${LPS3_ECL} "-DDISC=${LPS3_TEST_DISC}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/disc
            "-DINPUT=${LPS3_CORE};${LPS3_LIB};${LPS3_PPC};${LPS3_RSX};${LPS3_LV2};${LPS3_LOADER};${ldr_tests}/disc.lisp"
            -P ${ldr_tests}/disc.cmake)
    set_tests_properties(loader_disc PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 3000 LABELS oracle)
endif()
