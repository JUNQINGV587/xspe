# SPDX-License-Identifier: GPL-3.0-or-later
# The Motorola 680x0 family (src/isa/m68k/README.md, package ISA.M68K): one
# description, instantiated for each CPU model of XSPE_M68K_MODELS
# (model/<name>.lisp), all of them by default. Encodings from binutils
# (gen/, tools/isagen/m68k.lisp); the guest role (exec, exc, asm), the host role's
# encoders (enc) and prices (cost: core's generic CPU model).
# the build's models of the family (cmake/models.cmake)
xspe_isa_models(m68k ${CMAKE_CURRENT_LIST_DIR} m68000 m68008 m68010 m68ec020 m68020 m68ec030 m68030 m68ec040
    m68lc040 m68040 m68ec060 m68lc060 m68060 cpu32 scc68070)
# xspe_m68k_files(<var> <models> [<bus>]): the files of a description of
# MODELS (a list of model names) in load order, with the machine's memory
# map (bus.lisp, the m68k-bus switch) when BUS is true
function(xspe_m68k_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    xspe_isa_model_files(model_files m68k ${d} "${models}")
    set(l ${d}/package.lisp ${d}/model.lisp ${model_files})
    list(APPEND l ${d}/state.lisp)
    # a machine with a memory map (devices, mirrors: the Mega Drive) sets XSPE_M68K_BUS in its machine.cmake:
    # every read, write, fetch and interrupt acknowledge then goes through functions it defines again (bus.lisp,
    # before any body expands)
    if(ARGC GREATER 2 AND ARGV2)
        list(APPEND l ${d}/bus.lisp)
    endif()
    list(APPEND l ${d}/defm68k.lisp ${d}/gen/opcodes.lisp ${d}/ea.lisp
        ${d}/mmu.lisp ${d}/alu.lisp ${d}/move.lisp ${d}/shift.lisp ${d}/bits.lisp ${d}/bcd.lisp
        ${d}/flow.lisp ${d}/sys.lisp ${d}/fpu.lisp ${d}/exc.lisp ${d}/exec.lisp ${d}/asm.lisp ${d}/enc.lisp
        ${d}/cost.lisp ${d}/abi.lisp)
    set(${var} ${l} PARENT_SCOPE)
endfunction()
xspe_m68k_files(xspe_m68k_l "${XSPE_M68K_MODELS}" "${XSPE_M68K_BUS}")
list(APPEND XSPE_LISP ${xspe_m68k_l})
