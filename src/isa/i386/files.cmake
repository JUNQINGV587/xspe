# SPDX-License-Identifier: GPL-3.0-or-later
# IA-32 (src/isa/i386, package ISA.I386) on src/isa/x86's machinery: the
# x86 package, its float rules and defx86 (not its x86-64 state or forms).
# XSPE_I386_MODEL: the model the build loads (model/<name>.lisp: i486, i586,
# i686); XSPE_I386_FEATURES: the optional features it adds (the model file
# lists what it allows), written to <build>/gen/i386feat.lisp.
file(GLOB xspe_i386_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_i386_models REPLACE "\\.lisp$" "")
set(XSPE_I386_MODEL i686 CACHE STRING "IA-32 model: src/isa/i386/model/<model>.lisp (i486, i586, i686)")
set_property(CACHE XSPE_I386_MODEL PROPERTY STRINGS ${xspe_i386_models})
if(NOT XSPE_I386_MODEL IN_LIST xspe_i386_models)
    message(FATAL_ERROR "XSPE_I386_MODEL=${XSPE_I386_MODEL}: no such model (${xspe_i386_models})")
endif()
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
set(XSPE_I386_MARCH ${xspe_i386_march_${XSPE_I386_MODEL}})
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/../x86/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/../x86/flags.lisp
    ${CMAKE_CURRENT_LIST_DIR}/../x86/fp.lisp
    ${CMAKE_CURRENT_LIST_DIR}/../x86/x87.lisp
    ${CMAKE_CURRENT_LIST_DIR}/../x86/defx86.lisp
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model.lisp
    ${XSPE_I386_FEAT_LISP}
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_I386_MODEL}.lisp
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
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/cost/${xspe_i386_cost_${XSPE_I386_MODEL}}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/cost.lisp)
endif()
