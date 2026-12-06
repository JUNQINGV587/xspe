# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_PPC_MODEL: the PowerPC model the build loads (model/<name>.lisp, a
# core defmodel); a machine sets its default before this (the PS3's: cell)
file(GLOB xspe_ppc_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_ppc_models REPLACE "\\.lisp$" "")
set(XSPE_PPC_MODEL cell CACHE STRING "PowerPC CPU model: src/isa/ppc/model/<model>.lisp")
set_property(CACHE XSPE_PPC_MODEL PROPERTY STRINGS ${xspe_ppc_models})
if(NOT XSPE_PPC_MODEL IN_LIST xspe_ppc_models)
    message(FATAL_ERROR "XSPE_PPC_MODEL=${XSPE_PPC_MODEL}: no such model (${xspe_ppc_models})")
endif()
# xspe_ppc_files(<var> <model>): the description's files for MODEL in load
# order. The models whose operating environment is described (the feature
# :oea, oea.lisp: MSR, the SPRs, BATs, exceptions delivered), the 750
# family, load oea.lisp before the instructions. The tests of another model
# call it for that model (tests/isa/ppc/tests.cmake: gekko's).
set(xspe_ppc_oea_models gekko)
function(xspe_ppc_files var model)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    set(l ${d}/package.lisp ${d}/model/${model}.lisp ${d}/state.lisp ${d}/util.lisp)
    if(model IN_LIST xspe_ppc_oea_models)
        list(APPEND l ${d}/oea.lisp)
    endif()
    list(APPEND l ${d}/alu.lisp ${d}/branch.lisp ${d}/ldst.lisp ${d}/fpu.lisp ${d}/vmx.lisp ${d}/exec.lisp
        ${d}/asm.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_ppc_files(xspe_ppc_model_files ${XSPE_PPC_MODEL})
list(APPEND XSPE_LISP ${xspe_ppc_model_files})
