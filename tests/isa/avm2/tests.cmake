# SPDX-License-Identifier: GPL-3.0-or-later
# ActionScript 3 (src/isa/avm2), SWF/ABC parsers, and Flash AVM2 runtime tests.
set(avm2_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(avm2_optab ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM2} ${avm2_t}/optab.lisp ${avm2_t}/run.lisp)
xspe_eval_test(avm2_sem ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM2} ${avm2_t}/sem.lisp ${avm2_t}/run.lisp)
xspe_lower_test(avm2_sem ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM2} ${avm2_t}/sem.lisp)
xspe_eval_test(avm2_swfread ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM2} ${avm2_t}/swfread.lisp ${avm2_t}/run.lisp)
xspe_eval_test(avm2_abcread ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM2} ${avm2_t}/abcread.lisp ${avm2_t}/run.lisp)

set(avm2_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/hle/files.cmake)
set(flash_rt ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/files.cmake)
set(flash_vm ${XSPE_LISP})
set(XSPE_LISP ${avm2_saved})

xspe_eval_test(avm2_prog ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_rt} ${avm2_t}/prog.lisp
    ${avm2_t}/progrun.lisp)
xspe_lower_test(avm2_prog ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_rt} ${avm2_t}/prog.lisp)
xspe_eval_test(avm2_prog_lle ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_vm} ${avm2_t}/prog.lisp
    ${avm2_t}/progrun.lisp)
