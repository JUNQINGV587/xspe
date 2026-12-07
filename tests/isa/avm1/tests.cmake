# SPDX-License-Identifier: GPL-3.0-or-later
# ActionScript 1/2 (src/isa/avm1) and Flash AVM1 runtime tests.
set(avm1_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(avm1_optab ${XSPE_CORE} ${XSPE_AVM1} ${avm1_t}/optab.lisp ${avm1_t}/run.lisp)
xspe_eval_test(avm1_sem ${XSPE_CORE} ${XSPE_AVM1} ${avm1_t}/sem.lisp ${avm1_t}/run.lisp)
xspe_lower_test(avm1_sem ${XSPE_CORE} ${XSPE_AVM1} ${avm1_t}/sem.lisp)

set(avm1_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/hle/files.cmake)
set(flash_rt ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/flash/files.cmake)
set(flash_vm ${XSPE_LISP})
set(XSPE_LISP ${avm1_saved})

xspe_eval_test(avm1_prog ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_rt} ${avm1_t}/prog.lisp
    ${avm1_t}/progrun.lisp)
xspe_lower_test(avm1_prog ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_rt} ${avm1_t}/prog.lisp)
xspe_eval_test(avm1_prog_lle ${XSPE_CORE} ${XSPE_LIB} ${XSPE_AVM1} ${XSPE_AVM2} ${flash_vm} ${avm1_t}/prog.lisp
    ${avm1_t}/progrun.lisp)
