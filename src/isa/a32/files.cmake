# SPDX-License-Identifier: GPL-3.0-or-later
# AArch32's A32, T32 and T16 at EL0 (docs/a32-from-sail.md, src/isa/a32/README.md): the encodings from
# sail-arm's instrs32.sail (gen/, tools/sailscaf --arm32), the semantics by hand, and the guest role (exec).
# gen/stubs.lisp is not loaded: it is the scaffold the semantics are copied from.
#
# XSPE_A32_MODELS: the CPU models the build loads (cmake/models.cmake; model/<name>.lisp, each a core defmodel of
# the ISAs a32, t32, t16): a57 (the Switch's Cortex-A57, ARMv8-A's AArch32, the default), a9 (the PS Vita's
# Cortex-A9, ARMv7-A), arm7tdmi (the GBA's CPU and the DS's ARM7, ARMv4T), arm946e (the DS's ARM9, ARMv5TE) or
# arm11 (the 3DS's ARM11 MPCore, ARMv6K, VFPv2); a machine sets its default before this (docs/design.md, "CPU
# models"). The first keeps the ISAs' names, a later one takes a32-<model> ... (src/isa/a32/package.lisp): a
# machine of two lists first the one whose names the other areas use. XSPE_A32_MODEL, the one model's key before
# the list, is read as its first.
xspe_isa_old_model(a32 XSPE_A32_MODEL)
xspe_isa_models(a32 ${CMAKE_CURRENT_LIST_DIR} a57)
# xspe_a32_files(<var> <models>): the description's files before the bus and the bodies, for MODELS (a list):
# a test of one model calls it for that model (tests/isa/a32/tests.cmake)
function(xspe_a32_files var models)
    set(d ${CMAKE_CURRENT_FUNCTION_LIST_DIR})
    xspe_isa_model_files(model_files a32 ${d} "${models}")
    set(${var} ${d}/package.lisp ${model_files} ${d}/state.lisp PARENT_SCOPE)
endfunction()
xspe_a32_files(xspe_a32_head "${XSPE_A32_MODELS}")
list(APPEND XSPE_LISP ${xspe_a32_head})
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
