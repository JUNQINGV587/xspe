# SPDX-License-Identifier: GPL-3.0-or-later
# HLE firmware: SHA-1/NIDs, the calling convention and dispatchers, LV2 and
# sysPrxForUser, the libraries. Each checks itself (an error fails both
# runs) and must print the same in ctil and ECL.
set(hle_tests ${CMAKE_CURRENT_LIST_DIR})
foreach(t nid calls libs trap audio game sync2 save gcm)
    lps3_ecl_test(hle_${t} ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${hle_tests}/check.lisp ${hle_tests}/${t}.lisp)
endforeach()

# The scheduler: multi-thread programs and every LV2 synchronization object.
lps3_ecl_test(hle_sched ${LPS3_CORE} ${LPS3_LIB} ${LPS3_PPC} ${LPS3_RSX} ${LPS3_LV2} ${hle_tests}/check.lisp
    ${hle_tests}/schedprg.lisp ${hle_tests}/sched.lisp)
