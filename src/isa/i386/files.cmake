# SPDX-License-Identifier: GPL-3.0-or-later
# IA-32 (src/isa/i386, package ISA.I386) on src/isa/x86's machinery: the
# x86 package, its float rules and defx86 (not its x86-64 state or forms).
# XSPE_I386_MODELS: the build's model (cmake/models.cmake; model/<name>.lisp:
# i486, i586, i686), one only: the description is defined under one ISA,
# i386, whose forms and their table (defx86, tables.lisp) are not per model,
# so two models of the family in one build are refused by name.
# XSPE_I386_FEATURES: the optional features it adds (the model file lists
# what it allows), written to <build>/gen/i386feat.lisp.
xspe_isa_old_model(i386 XSPE_I386_MODEL)
xspe_isa_models(i386 ${CMAKE_CURRENT_LIST_DIR} i686)
list(LENGTH XSPE_I386_MODELS xspe_i386_n)
if(NOT xspe_i386_n EQUAL 1)
    message(FATAL_ERROR "XSPE_I386_MODELS=${XSPE_I386_MODELS}: one model only (the IA-32 description is defined "
        "under one ISA, i386; two models of the family in one build are not described)")
endif()
list(GET XSPE_I386_MODELS 0 xspe_i386_model)
set(XSPE_I386_FEATURES "" CACHE STRING "IA-32 optional features of the model (a list: mmx, sep, fxsr, sse)")
set(xspe_i386_feat ":${XSPE_I386_FEATURES}")
string(REPLACE ";" " :" xspe_i386_feat "${xspe_i386_feat}")
if(xspe_i386_feat STREQUAL ":")
    set(xspe_i386_feat "")
endif()
set(xspe_i386_feat_lisp ";;;; i386feat.lisp - the IA-32 model's optional features (XSPE_I386_FEATURES). GENERATED at configure time.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(in-package :isa.i386)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setq *i386-extra-features* '(${xspe_i386_feat})))
")
set(XSPE_I386_FEAT_LISP ${XSPE_GEN_DIR}/i386feat.lisp)
if(EXISTS ${XSPE_I386_FEAT_LISP})
    file(READ ${XSPE_I386_FEAT_LISP} xspe_i386_old)
endif()
if(NOT "${xspe_i386_old}" STREQUAL "${xspe_i386_feat_lisp}")
    file(WRITE ${XSPE_I386_FEAT_LISP} "${xspe_i386_feat_lisp}")
endif()
# the compiler's -march for the model (an i386 CPU host's C, cmake/i386host.cmake)
set(xspe_i386_march_i486 i486)
set(xspe_i386_march_i586 pentium)
set(xspe_i386_march_i686 pentiumpro)
if("mmx" IN_LIST XSPE_I386_FEATURES)
    set(xspe_i386_march_i586 pentium-mmx)
    set(xspe_i386_march_i686 pentium2)
endif()
if("sse" IN_LIST XSPE_I386_FEATURES)
    set(xspe_i386_march_i686 pentium3)
endif()
set(XSPE_I386_MARCH ${xspe_i386_march_${xspe_i386_model}})
# src/isa/x86's files by their normal path (no ".."): with x86 also the CPU host, ctil sees the same
# file names in both lists, and a macro defined again in the same file is not refused (tools/ctil/src/eval.c)
get_filename_component(xspe_i386_x86 ${CMAKE_CURRENT_LIST_DIR}/../x86 ABSOLUTE)
list(APPEND XSPE_LISP
    ${xspe_i386_x86}/package.lisp
    ${xspe_i386_x86}/flags.lisp
    ${xspe_i386_x86}/fp.lisp
    ${xspe_i386_x86}/x87.lisp
    ${xspe_i386_x86}/defx86.lisp
    ${xspe_i386_x86}/x87stack.lisp
    ${xspe_i386_x86}/x87forms.lisp
    ${xspe_i386_x86}/encfit.lisp
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model.lisp
    ${XSPE_I386_FEAT_LISP}
    ${XSPE_I386_MODEL_FILES}
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp)
# a machine's memory map under the loads, stores and fetches (bus.lisp), before any body expands
if(XSPE_I386_BUS)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/bus.lisp)
endif()
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/defi386.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/gp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/sse.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/unread.lisp
    ${CMAKE_CURRENT_LIST_DIR}/x87.lisp
    ${CMAKE_CURRENT_LIST_DIR}/x87f.lisp
    ${CMAKE_CURRENT_LIST_DIR}/mmx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/enc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tables.lisp)
# the host layer's family (src/isel/files.cmake): IA-32 shares x86-64's form reading (src/isel/host-x86.lisp)
set(XSPE_ISEL_FAMILY_i386 x86)
# the guest role (a machine whose guests include i386): decoding guest code, the executor, the step
if("i386" IN_LIST XSPE_GUESTS)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/guest.lisp)
endif()
# the host role (XSPE_HOST=i386): the model's cost model (cost.lisp; cost/<model>.lisp sets *cost-cpu*)
set(xspe_i386_cost_i486 i486)
set(xspe_i386_cost_i586 p5)
set(xspe_i386_cost_i686 p6)
if(XSPE_HOST STREQUAL "i386")
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/cost/${xspe_i386_cost_${xspe_i386_model}}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
endif()
