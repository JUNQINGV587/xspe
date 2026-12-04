# SPDX-License-Identifier: GPL-3.0-or-later
# The Java Virtual Machine (src/isa/jvm): the opcode table against
# [JVMS21] chapter 7; the instructions on the specification's values.
set(jvm_t ${CMAKE_CURRENT_LIST_DIR})
xspe_jvm_files(jvm_l "jdk102;se21")
xspe_eval_test(jvm_optab ${XSPE_CORE} ${jvm_l} ${jvm_t}/optab.lisp ${jvm_t}/run.lisp)
# each instruction on values of the specification, two models, evaluated and lowered
set(jvm_sem_cases ${jvm_t}/cases.lisp ${jvm_t}/semstack.lisp ${jvm_t}/semarith.lisp ${jvm_t}/semflow.lisp
    ${jvm_t}/semobj.lisp ${jvm_t}/fixture.lisp)
xspe_eval_test(jvm_sem ${XSPE_CORE} ${jvm_l} ${jvm_sem_cases} ${jvm_t}/sem.lisp ${jvm_t}/run.lisp)
xspe_lower_test(jvm_sem ${XSPE_CORE} ${jvm_l} ${jvm_sem_cases} ${jvm_t}/sem.lisp)
# the class reader (src/lib/jclass.lisp) on our own class, assembled
xspe_eval_test(jvm_clsread ${XSPE_CORE} ${XSPE_LIB} ${jvm_l} ${jvm_t}/jvmtest.lisp ${jvm_t}/clsread.lisp ${jvm_t}/run.lisp)
# our own class run by the runtime (src/sys/jvm), each model, evaluated and lowered
set(jvm_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/jvm/files.cmake)
include(${PROJECT_SOURCE_DIR}/src/sys/jvm/hle/files.cmake)
set(jvm_rt ${XSPE_LISP})
set(XSPE_LISP ${jvm_saved})
xspe_eval_test(jvm_prog ${XSPE_CORE} ${XSPE_LIB} ${jvm_l} ${jvm_rt} ${jvm_t}/jvmtest.lisp ${jvm_t}/prog.lisp
    ${jvm_t}/progrun.lisp)
xspe_lower_test(jvm_prog ${XSPE_CORE} ${XSPE_LIB} ${jvm_l} ${jvm_rt} ${jvm_t}/jvmtest.lisp ${jvm_t}/prog.lisp)
# the same without the HLE (lle): the first reference to the class library stops the run
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/jvm/files.cmake)
set(jvm_vm ${XSPE_LISP})
set(XSPE_LISP ${jvm_saved})
xspe_eval_test(jvm_prog_lle ${XSPE_CORE} ${XSPE_LIB} ${jvm_l} ${jvm_vm} ${jvm_t}/jvmtest.lisp ${jvm_t}/prog.lisp
    ${jvm_t}/progrun.lisp)
