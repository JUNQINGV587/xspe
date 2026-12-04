# SPDX-License-Identifier: GPL-3.0-or-later
# AArch32's A32, T32 and T16 at EL0 (docs/a32-from-sail.md, src/isa/a32/README.md): the encodings from
# sail-arm's instrs32.sail (gen/, tools/sailscaf --arm32), the semantics by hand, and the guest role (exec).
# gen/stubs.lisp is not loaded: it is the scaffold the semantics are copied from.
#
# XSPE_A32_MODEL: the CPU model the build loads (model/<name>.lisp, a core defmodel of the ISAs a32, t32, t16):
# a57 (the Switch's Cortex-A57, ARMv8-A's AArch32, the default), a9 (the PS Vita's Cortex-A9, ARMv7-A), arm7tdmi
# (the DS's ARM7, ARMv4T), arm946e (the DS's ARM9, ARMv5TE) or arm11 (the 3DS's ARM11 MPCore, ARMv6K, VFPv2); a
# machine sets its default before this (docs/design.md, "CPU models").
file(GLOB xspe_a32_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_a32_models REPLACE "\\.lisp$" "")
set(XSPE_A32_MODEL a57 CACHE STRING "AArch32 CPU model: src/isa/a32/model/<model>.lisp (a57, a9, arm7tdmi, arm946e, arm11)")
set_property(CACHE XSPE_A32_MODEL PROPERTY STRINGS ${xspe_a32_models})
if(NOT XSPE_A32_MODEL IN_LIST xspe_a32_models)
    message(FATAL_ERROR "XSPE_A32_MODEL=${XSPE_A32_MODEL}: no such model (${xspe_a32_models})")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_A32_MODEL}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp)
# a machine's memory map under the loads, stores and fetches (bus.lisp), before any body expands
if(XSPE_A32_BUS)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/bus.lisp)
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/defa.lisp
    ${CMAKE_CURRENT_LIST_DIR}/arch.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mode.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cp15.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/enc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/shift.lisp
    ${CMAKE_CURRENT_LIST_DIR}/int.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mul.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ldst.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ldm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/branch.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sys.lisp
    ${CMAKE_CURRENT_LIST_DIR}/priv.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sat.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ext.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thumb-int.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thumb-media.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thumb-ldst.lisp
    ${CMAKE_CURRENT_LIST_DIR}/thumb-branch.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sync.lisp
    ${CMAKE_CURRENT_LIST_DIR}/armfp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vfp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vfpldst.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon-int.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon-sh.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon-fp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon-mem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/neon-perm.lisp
    ${CMAKE_CURRENT_LIST_DIR}/crypto.lisp
    ${CMAKE_CURRENT_LIST_DIR}/exec.lisp
)
