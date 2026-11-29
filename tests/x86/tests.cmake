# SPDX-License-Identifier: GPL-3.0-or-later
# x86-64: semantics on sample values and the emitter's bytes, through ctil and ECL.
set(x86_t ${CMAKE_CURRENT_LIST_DIR})
lps3_ecl_test(x86_sem ${LPS3_CORE} ${LPS3_X86} ${x86_t}/sem.lisp)
lps3_ecl_test(x86_vec ${LPS3_CORE} ${LPS3_X86} ${x86_t}/vec.lisp)
lps3_ecl_test(x86_enc ${LPS3_CORE} ${LPS3_X86} ${x86_t}/enc.lisp)
lps3_ecl_test(x86_semall ${LPS3_CORE} ${LPS3_X86} ${x86_t}/semall.lisp)

# the generated Lisp against its generator (the SDM's PDF and pdftotext, -DLPS3_REGEN=ON)
if(LPS3_REGEN AND TARGET sdmgen)
    add_test(NAME x86_regen
        COMMAND ${CMAKE_COMMAND} -DSDMGEN=$<TARGET_FILE:sdmgen> -DPDFTOTEXT=${LPS3_PDFTOTEXT} -DPDF=${LPS3_SDM_PDF}
            -DSHA=${LPS3_SDM_SHA256} "-DOVERRIDES=${LPS3_SDM_OVERRIDES}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/x86_regen
            -DREF=${PROJECT_SOURCE_DIR}/src/target/x86/gen -P ${x86_t}/regen.cmake)
endif()
