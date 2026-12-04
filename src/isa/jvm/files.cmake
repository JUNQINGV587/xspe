# SPDX-License-Identifier: GPL-3.0-or-later
# The Java Virtual Machine (src/isa/jvm/README.md, docs/isa.md): one
# description, instantiated for each edition of XSPE_JVM_MODELS
# (model/<name>.lisp), each its own ISA on one state. A guest only.
file(GLOB xspe_jvm_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_jvm_models REPLACE "\\.lisp$" "")
set(XSPE_JVM_MODELS se21 CACHE STRING "JVM editions: src/isa/jvm/model/<model>.lisp, a list")
foreach(m ${XSPE_JVM_MODELS})
    if(NOT m IN_LIST xspe_jvm_models)
        message(FATAL_ERROR "XSPE_JVM_MODELS: no model ${m} (${xspe_jvm_models})")
    endif()
endforeach()
# xspe_jvm_files(<var> <models>): the files of a description of MODELS (a
# list of model names) in load order. A test of some models calls it.
function(xspe_jvm_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    set(l ${d}/package.lisp ${d}/model.lisp)
    foreach(m ${models})
        list(APPEND l ${d}/model/${m}.lisp)
    endforeach()
    list(APPEND l ${d}/optab.lisp ${d}/state.lisp ${d}/defjvm.lisp ${d}/stack.lisp ${d}/arith.lisp ${d}/flow.lisp
        ${d}/array.lisp ${d}/object.lisp
        ${d}/exec.lisp ${d}/asm.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_jvm_files(xspe_jvm_l "${XSPE_JVM_MODELS}")
list(APPEND XSPE_LISP ${xspe_jvm_l})
