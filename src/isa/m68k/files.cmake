# SPDX-License-Identifier: GPL-3.0-or-later
# The Motorola 680x0 family (src/isa/m68k/README.md, package ISA.M68K): one
# description, instantiated for each CPU model of XSPE_M68K_MODELS
# (model/<name>.lisp), all of them by default. Encodings from binutils
# (gen/, tools/m68kgen); the guest role (exec, exc, asm), the host role's
# encoders (enc) and prices (cost: core's generic CPU model).
file(GLOB xspe_m68k_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_m68k_models REPLACE "\\.lisp$" "")
set(XSPE_M68K_MODELS m68000 m68008 m68010 m68ec020 m68020 m68ec030 m68030 m68ec040 m68lc040 m68040
    m68ec060 m68lc060 m68060 cpu32 scc68070 CACHE STRING "680x0 CPU models: src/isa/m68k/model/<model>.lisp, a list")
foreach(m ${XSPE_M68K_MODELS})
    if(NOT m IN_LIST xspe_m68k_models)
        message(FATAL_ERROR "XSPE_M68K_MODELS: no model ${m} (${xspe_m68k_models})")
    endif()
endforeach()
# xspe_m68k_files(<var> <models>): the files of a description of MODELS
# (a list of model names) in load order
function(xspe_m68k_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    set(l ${d}/package.lisp ${d}/model.lisp)
    foreach(m ${models})
        list(APPEND l ${d}/model/${m}.lisp)
    endforeach()
    list(APPEND l ${d}/state.lisp ${d}/defm68k.lisp ${d}/gen/opcodes.lisp ${d}/ea.lisp
        ${d}/mmu.lisp ${d}/alu.lisp ${d}/move.lisp ${d}/shift.lisp ${d}/bits.lisp ${d}/bcd.lisp
        ${d}/flow.lisp ${d}/sys.lisp ${d}/fpu.lisp ${d}/exc.lisp ${d}/exec.lisp ${d}/asm.lisp ${d}/enc.lisp ${d}/cost.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_m68k_files(xspe_m68k_l "${XSPE_M68K_MODELS}")
list(APPEND XSPE_LISP ${xspe_m68k_l})
