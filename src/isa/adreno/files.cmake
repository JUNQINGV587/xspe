# SPDX-License-Identifier: GPL-3.0-or-later
# Qualcomm's Adreno GPUs (src/isa/adreno/README.md): the register database and ir3's encodings, generated
# from Mesa's freedreno XML (gen/, tools/adrenogen), their lookups (defregs.lisp, defir3.lisp), the packet
# headers (pm4.lisp), ir3's decoder and encoder (ir3.lisp), its ALU semantics (alu.lisp), the formats
# (format.lisp), the a6xx as an abstract graphics host (host.lisp), the
# kernel's devices (kmd.lisp: msm DRM, KGSL; the resolute tools/ctil/resolute/adreno).
# XSPE_ADRENO_MODEL: the GPU the build describes (model/<name>.lisp, a core defmodel of role :gpu): a610
# (a6xx, the Snapdragon 662's) by default, a830 (a8xx, the Snapdragon 8 Elite's).
file(GLOB xspe_adreno_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_adreno_models REPLACE "\\.lisp$" "")
set(XSPE_ADRENO_MODEL a610 CACHE STRING "Adreno model: src/isa/adreno/model/<model>.lisp")
set_property(CACHE XSPE_ADRENO_MODEL PROPERTY STRINGS ${xspe_adreno_models})
if(NOT XSPE_ADRENO_MODEL IN_LIST xspe_adreno_models)
    message(FATAL_ERROR "XSPE_ADRENO_MODEL=${XSPE_ADRENO_MODEL}: no such model (${xspe_adreno_models})")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_ADRENO_MODEL}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defregs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/regs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defir3.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/ir3.lisp
    ${CMAKE_CURRENT_LIST_DIR}/pm4.lisp
    ${CMAKE_CURRENT_LIST_DIR}/ir3.lisp
    ${CMAKE_CURRENT_LIST_DIR}/alu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/host.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kmd.lisp)
