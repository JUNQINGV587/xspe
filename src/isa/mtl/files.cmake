# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_MTL_MODEL: the Apple GPU family model (model/<name>.lisp, a core
# defmodel): apple7, apple8, apple9, apple10, or apple11.
file(GLOB xspe_mtl_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_mtl_models REPLACE "\\.lisp$" "")
set(xspe_mtl_default_model "apple7")
if(DEFINED XSPE_MTL_FAMILY AND XSPE_MTL_FAMILY IN_LIST xspe_mtl_models)
    set(xspe_mtl_default_model "${XSPE_MTL_FAMILY}")
endif()
set(XSPE_MTL_MODEL "${xspe_mtl_default_model}" CACHE STRING "Metal Apple GPU family model: src/isa/mtl/model/<model>.lisp")
set_property(CACHE XSPE_MTL_MODEL PROPERTY STRINGS ${xspe_mtl_models})
if(NOT XSPE_MTL_MODEL IN_LIST xspe_mtl_models)
    message(FATAL_ERROR "XSPE_MTL_MODEL=${XSPE_MTL_MODEL}: no such model (${xspe_mtl_models})")
endif()

list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_MTL_MODEL}.lisp
    ${CMAKE_CURRENT_LIST_DIR}/registry.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/enums.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/types.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/structs.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/cmds.lisp
    ${CMAKE_CURRENT_LIST_DIR}/limits.lisp
    ${CMAKE_CURRENT_LIST_DIR}/gen/limits.lisp
    ${XSPE_MTL_LIMITS_LISP}
    ${CMAKE_CURRENT_LIST_DIR}/gen/formats.lisp
    ${XSPE_MTL_FORMATS_LISP}
    ${CMAKE_CURRENT_LIST_DIR}/format.lisp
    ${CMAKE_CURRENT_LIST_DIR}/layout.lisp
    ${CMAKE_CURRENT_LIST_DIR}/arena.lisp
    ${CMAKE_CURRENT_LIST_DIR}/defmtl.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sem.lisp
    ${CMAKE_CURRENT_LIST_DIR}/pipe.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cost/apple-m5.lisp
    ${CMAKE_CURRENT_LIST_DIR}/host.lisp
    ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sampler.lisp)
