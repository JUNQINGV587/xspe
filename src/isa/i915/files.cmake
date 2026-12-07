# SPDX-License-Identifier: GPL-3.0-or-later
# Intel's integrated GPUs (src/isa/i915/README.md): the commands, structs, enums and MMIO registers of genxml and
# the EU's instruction encodings and opcodes, generated from Mesa (gen/, tools/i915gen), their lookups
# (genxml.lisp, defeu.lisp), and the kernel's i915 and xe drivers' interfaces (kmd.lisp)
# and the freebsd-drm host's steps over them (drm.lisp).
# XSPE_I915_MODEL: the GPU the build describes (model/<name>.lisp, a core defmodel of role :gpu), one a
# generation from i965 (gen 4) to nvl (Xe3P); cfl (Coffee Lake GT2, gen 9.5, the UHD Graphics 630) by default.
file(GLOB xspe_i915_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_i915_models REPLACE "\\.lisp$" "")
set(XSPE_I915_MODEL cfl CACHE STRING "Intel GPU model: src/isa/i915/model/<model>.lisp")
set_property(CACHE XSPE_I915_MODEL PROPERTY STRINGS ${xspe_i915_models})
if(NOT XSPE_I915_MODEL IN_LIST xspe_i915_models)
    message(FATAL_ERROR "XSPE_I915_MODEL=${XSPE_I915_MODEL}: no such model (${xspe_i915_models})")
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_I915_MODEL}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/genxml.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/structs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/cmds.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/mmio.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defeu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/eu.lisp
    ${CMAKE_CURRENT_LIST_DIR}/kmd.lisp
    ${CMAKE_CURRENT_LIST_DIR}/drm.lisp)
