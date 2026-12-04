# SPDX-License-Identifier: GPL-3.0-or-later
# The Java Virtual Machine (src/isa/jvm): the opcode table against
# [JVMS21] chapter 7.
set(jvm_t ${CMAKE_CURRENT_LIST_DIR})
xspe_jvm_files(jvm_l "jdk102;se21")
xspe_eval_test(jvm_optab ${XSPE_CORE} ${jvm_l} ${jvm_t}/optab.lisp ${jvm_t}/run.lisp)
