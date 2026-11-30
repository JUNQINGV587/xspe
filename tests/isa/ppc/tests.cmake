# SPDX-License-Identifier: GPL-3.0-or-later
# PPU: assembled programs run through ppu-step (ctil --eval, golden output).
set(PPU_T ${CMAKE_CURRENT_LIST_DIR})
lps3_eval_test(ppu_int ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/int.lisp)
lps3_eval_test(ppu_flow ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/flow.lisp)
lps3_eval_test(ppu_fpu ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/fpu.lisp)
lps3_eval_test(ppu_vmx ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/vmx.lisp)
lps3_eval_test(ppu_decode ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/harness.lisp ${PPU_T}/decode.lisp)

# the PowerPC model mechanism (src/isa/ppc/model.lisp) and the build's model
lps3_eval_test(ppu_model ${LPS3_CORE} ${LPS3_PPC} ${PPU_T}/model.lisp)
