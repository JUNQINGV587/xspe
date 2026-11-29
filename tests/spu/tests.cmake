# SPDX-License-Identifier: GPL-3.0-or-later
# SPU and MFC: short assembled programs through ctil and ECL.
set(spu_t ${CMAKE_CURRENT_LIST_DIR})
set(spu_lisp ${PROJECT_SOURCE_DIR}/src/spu)

# the float engine alone: cheap enough for ctil's evaluator today
lps3_ecl_test(spu_soft ${LPS3_CORE} ${spu_lisp}/state.lisp ${spu_lisp}/soft.lisp ${spu_t}/soft.lisp)

# The whole ISA. ctil's evaluator re-expands macros on every evaluation and
# has no GC yet, so loading the ~200 definsns takes about 10 GB there: these
# stay off until ctil collects garbage (-DLPS3_SPU_FULL_TESTS=ON to run).
option(LPS3_SPU_FULL_TESTS "SPU tests that load the whole ISA in ctil" OFF)
if(LPS3_SPU_FULL_TESTS)
    lps3_ecl_test(spu_isa ${LPS3_LISP} ${spu_t}/isa.lisp)
    lps3_ecl_test(spu_alu ${LPS3_LISP} ${spu_t}/util.lisp ${spu_t}/alu.lisp)
    lps3_ecl_test(spu_branch ${LPS3_LISP} ${spu_t}/util.lisp ${spu_t}/branch.lisp)
    lps3_ecl_test(spu_float ${LPS3_LISP} ${spu_t}/util.lisp ${spu_t}/float.lisp)
    lps3_ecl_test(spu_dma ${LPS3_LISP} ${spu_t}/util.lisp ${spu_t}/dma.lisp)
endif()
