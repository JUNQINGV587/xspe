# SPDX-License-Identifier: GPL-3.0-or-later
# SPU and MFC: short assembled programs through ctil and ECL.
set(spu_t ${CMAKE_CURRENT_LIST_DIR})
set(spu_lisp ${PROJECT_SOURCE_DIR}/src/spu)

# the float engine alone: cheap enough for ctil's evaluator today
lps3_ecl_test(spu_soft ${LPS3_CORE} ${spu_lisp}/state.lisp ${spu_lisp}/soft.lisp ${spu_t}/soft.lisp)
