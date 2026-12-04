# SPDX-License-Identifier: GPL-3.0-or-later
# The DEC Alpha AXP family (src/isa/alpha/README.md, package ISA.ALPHA):
# one description, instantiated for each CPU model of XSPE_ALPHA_MODELS
# (model/<name>.lisp), all of them by default. Encodings from binutils
# (gen/, tools/alphagen); the guest role (exec, pal, asm); the host role
# (enc, cost).
file(GLOB xspe_alpha_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_alpha_models REPLACE "\\.lisp$" "")
set(XSPE_ALPHA_MODELS ev4 ev45 ev5 ev56 pca56 ev6 ev67 ev68 CACHE STRING
    "Alpha CPU models: src/isa/alpha/model/<model>.lisp, a list")
foreach(m ${XSPE_ALPHA_MODELS})
    if(NOT m IN_LIST xspe_alpha_models)
        message(FATAL_ERROR "XSPE_ALPHA_MODELS: no model ${m} (${xspe_alpha_models})")
    endif()
endforeach()
# xspe_alpha_files(<var> <models>): the files of a description of MODELS (a
# list of model names) in load order
function(xspe_alpha_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    set(l ${d}/package.lisp ${d}/model.lisp)
    foreach(m ${models})
        list(APPEND l ${d}/model/${m}.lisp)
    endforeach()
    list(APPEND l ${d}/state.lisp ${d}/defalpha.lisp ${d}/gen/opcodes.lisp ${d}/lat.lisp ${d}/int.lisp
        ${d}/byte.lisp ${d}/ieee.lisp ${d}/vax.lisp ${d}/pal.lisp ${d}/exec.lisp ${d}/asm.lisp ${d}/enc.lisp
        ${d}/cost.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_alpha_files(xspe_alpha_l "${XSPE_ALPHA_MODELS}")
list(APPEND XSPE_LISP ${xspe_alpha_l})
