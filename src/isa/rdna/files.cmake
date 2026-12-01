# SPDX-License-Identifier: GPL-3.0-or-later
# AMD RDNA (gfx10), the shader ISA of the PS5's GPU (src/isa/rdna/README.md):
# a stub. The state of a wave, the encoding families of RDNA 2's guide
# (formats.lisp) and the run-time classifier of a first dword; the opcode
# table (gen/<model>.lisp, by a gfx10 variant of tools/gcngen) is to be
# generated, and nothing has semantics yet.
# XSPE_RDNA_MODEL: the RDNA model the build loads (model/<name>.lisp, a core
# defmodel: what differs between gfx10 GPUs; the families are shared).
# gfx1013 (the PS5's, after AnyPS5) by default, gfx1030 (the RDNA 2 guide).
file(GLOB xspe_rdna_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_rdna_models REPLACE "\\.lisp$" "")
set(XSPE_RDNA_MODEL gfx1013 CACHE STRING "RDNA model: src/isa/rdna/model/<model>.lisp")
set_property(CACHE XSPE_RDNA_MODEL PROPERTY STRINGS ${xspe_rdna_models})
if(NOT XSPE_RDNA_MODEL IN_LIST xspe_rdna_models)
    message(FATAL_ERROR "XSPE_RDNA_MODEL=${XSPE_RDNA_MODEL}: no such model (${xspe_rdna_models})")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_RDNA_MODEL}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defrdna.lisp
    ${CMAKE_CURRENT_LIST_DIR}/formats.lisp)
# the model's opcode table, once generated
if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/gen/${XSPE_RDNA_MODEL}.lisp)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/gen/${XSPE_RDNA_MODEL}.lisp)
endif()
