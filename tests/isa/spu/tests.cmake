# SPDX-License-Identifier: GPL-3.0-or-later
# SPU and MFC: short assembled programs (ctil --eval, golden output).
set(spu_t ${CMAKE_CURRENT_LIST_DIR})
set(spu_lisp ${PROJECT_SOURCE_DIR}/src/isa/spu)

# the float engine alone
lps3_eval_test(spu_soft ${LPS3_CORE} ${spu_lisp}/package.lisp ${spu_lisp}/state.lisp ${spu_lisp}/soft.lisp ${spu_t}/soft.lisp)

lps3_eval_test(spu_isa ${LPS3_CORE} ${LPS3_SPU} ${spu_t}/isa.lisp)
lps3_eval_test(spu_alu ${LPS3_CORE} ${LPS3_SPU} ${spu_t}/util.lisp ${spu_t}/alu.lisp)
lps3_eval_test(spu_branch ${LPS3_CORE} ${LPS3_SPU} ${spu_t}/util.lisp ${spu_t}/branch.lisp)
lps3_eval_test(spu_float ${LPS3_CORE} ${LPS3_SPU} ${spu_t}/util.lisp ${spu_t}/float.lisp)
lps3_eval_test(spu_dma ${LPS3_CORE} ${LPS3_SPU} ${spu_t}/util.lisp ${spu_t}/dma.lisp)
