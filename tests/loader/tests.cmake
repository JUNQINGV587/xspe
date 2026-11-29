# SPDX-License-Identifier: GPL-3.0-or-later
# The loader: crypto and inflate vectors, ISO 9660 / PARAM.SFO, SELF
# decryption of a SELF built here, ELF loading and import binding, boot.
# Each checks itself and must print the same in ctil and ECL.
set(ldr_tests ${CMAKE_CURRENT_LIST_DIR})
foreach(t crypto elf self iso)
    lps3_ecl_test(loader_${t} ${LPS3_CORE} ${LPS3_PPU} ${LPS3_HLE} ${LPS3_LOADER}
        ${ldr_tests}/check.lisp ${ldr_tests}/mkelf.lisp ${ldr_tests}/${t}.lisp)
endforeach()
