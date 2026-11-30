# SPDX-License-Identifier: GPL-3.0-or-later
lps3_eval_test(isel_spu ${LPS3_CORE} ${LPS3_PPC} ${LPS3_SPU} ${LPS3_SPIRV} ${LPS3_X86} ${LPS3_ISEL} ${CMAKE_CURRENT_LIST_DIR}/spu.lisp)
lps3_eval_test(isel_tile ${LPS3_CORE} ${LPS3_PPC} ${LPS3_SPU} ${LPS3_SPIRV} ${LPS3_X86} ${LPS3_ISEL} ${CMAKE_CURRENT_LIST_DIR}/tile.lisp)
lps3_eval_test(isel_ppu ${LPS3_CORE} ${LPS3_PPC} ${LPS3_SPU} ${LPS3_SPIRV} ${LPS3_X86} ${LPS3_ISEL} ${CMAKE_CURRENT_LIST_DIR}/ppu.lisp)
