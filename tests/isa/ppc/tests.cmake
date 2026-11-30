# SPDX-License-Identifier: GPL-3.0-or-later
# PPU: assembled programs run through ppu-step, in ctil and in ECL.
set(PPU_T ${CMAKE_CURRENT_LIST_DIR})
lps3_ecl_test(ppu_int ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/int.lisp)
lps3_ecl_test(ppu_flow ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/flow.lisp)
lps3_ecl_test(ppu_fpu ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/fpu.lisp)
lps3_ecl_test(ppu_vmx ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/vmx.lisp)
lps3_ecl_test(ppu_decode ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/decode.lisp)
