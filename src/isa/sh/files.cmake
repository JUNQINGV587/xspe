# SPDX-License-Identifier: GPL-3.0-or-later
# The SuperH family (src/isa/sh/README.md, package ISA.SH): one
# description, instantiated for each CPU model of XSPE_SH_MODELS
# (model/<name>.lisp), all of them by default. Encodings from binutils
# (gen/, tools/shgen); the guest role (exec, exc, asm).
file(GLOB xspe_sh_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_sh_models REPLACE "\\.lisp$" "")
set(XSPE_SH_MODELS sh1 sh2 sh3 sh4 CACHE STRING "SuperH CPU models: src/isa/sh/model/<model>.lisp, a list")
foreach(m ${XSPE_SH_MODELS})
    if(NOT m IN_LIST xspe_sh_models)
        message(FATAL_ERROR "XSPE_SH_MODELS: no model ${m} (${xspe_sh_models})")
    endif()
endforeach()
# xspe_sh_files(<var> <models>): the files of a description of MODELS (a
# list of model names) in load order
function(xspe_sh_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    set(l ${d}/package.lisp ${d}/model.lisp)
    foreach(m ${models})
        list(APPEND l ${d}/model/${m}.lisp)
    endforeach()
    list(APPEND l ${d}/state.lisp ${d}/defsh.lisp ${d}/gen/opcodes.lisp ${d}/alu.lisp ${d}/move.lisp
        ${d}/flow.lisp ${d}/fpu.lisp ${d}/mmu.lisp ${d}/exc.lisp ${d}/exec.lisp ${d}/asm.lisp
        ${d}/enc.lisp ${d}/cost.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_sh_files(xspe_sh_l "${XSPE_SH_MODELS}")
list(APPEND XSPE_LISP ${xspe_sh_l})
