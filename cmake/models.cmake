# SPDX-License-Identifier: GPL-3.0-or-later
# A build's models of an ISA family (docs/design.md, "CPU models"; src/core/model.lisp): XSPE_<FAMILY>_MODELS, a
# list of the family's src/isa/<family>/model/<name>.lisp, every one a model of the build, its description
# expanded once per model. The list's order is the load order, and it decides the names: in a family whose model
# files name one ISA (AArch32's a32, t32 and t16), the first model listed keeps that ISA's name and each later one
# takes <isa>-<model> (DEFINE-MODEL-FAMILY), so a machine lists the model whose names other areas use first.
#
# xspe_isa_models(<family> <dir> <default>...): XSPE_<FAMILY>_MODELS, a cache list whose default is DEFAULT (a
# machine's machine.cmake may set it before, as a cache or an ordinary variable); each name checked against
# <dir>/model/*.lisp, an unknown one refused with the models there. Sets XSPE_<FAMILY>_MODEL_FILES, the models'
# files in the list's order, in the caller's scope.
function(xspe_isa_models family dir)
    string(TOUPPER ${family} f)
    set(XSPE_${f}_MODELS ${ARGN} CACHE STRING
        "${family} CPU models: src/isa/${family}/model/<model>.lisp, a list, in load order (the first keeps the names)")
    xspe_isa_model_files(files ${family} ${dir} "${XSPE_${f}_MODELS}")
    set(XSPE_${f}_MODEL_FILES ${files} PARENT_SCOPE)
endfunction()

# xspe_isa_model_files(<var> <family> <dir> <models>): the files of MODELS (a list) in its order, each checked
# against <dir>/model/*.lisp (a test that loads models of its own calls it too)
function(xspe_isa_model_files var family dir models)
    string(TOUPPER ${family} f)
    file(GLOB there RELATIVE ${dir}/model ${dir}/model/*.lisp)
    list(TRANSFORM there REPLACE "\\.lisp$" "")
    list(SORT there)
    if(NOT models)
        message(FATAL_ERROR "XSPE_${f}_MODELS is empty: name at least one of the models there (${there})")
    endif()
    set(l)
    foreach(m ${models})
        if(NOT m IN_LIST there)
            string(REPLACE ";" " " names "${there}")
            message(FATAL_ERROR "XSPE_${f}_MODELS: no model ${m} in ${dir}/model (there: ${names})")
        endif()
        list(APPEND l ${dir}/model/${m}.lisp)
    endforeach()
    set(${var} ${l} PARENT_SCOPE)
endfunction()

# xspe_isa_old_model(<family> <old>): the key a family had for a build's one model before its list
# (XSPE_A32_MODEL). When the cache has it, its model takes the list's first place (the machine's default, or the
# list given) and the later models stay (a machine's second CPU), said once with the values, and the old key leaves
# the cache. A machine calls it after setting its default list, before it reads the list.
function(xspe_isa_old_model family old)
    string(TOUPPER ${family} f)
    if(NOT DEFINED CACHE{${old}})
        return()
    endif()
    set(was "$CACHE{${old}}")
    set(l "${XSPE_${f}_MODELS}")
    set(first "")
    if(l)
        list(GET l 0 first)
        list(REMOVE_AT l 0)
        list(REMOVE_ITEM l ${was})
    endif()
    set(l ${was} ${l})
    string(REPLACE ";" " " shown "${l}")
    if(first STREQUAL "")
        set(place "the list was empty")
    else()
        set(place "in place of its first, ${first}")
    endif()
    message(NOTICE "${old}=${was}, the key of a build's one ${family} model before XSPE_${f}_MODELS, is read as "
        "XSPE_${f}_MODELS=${shown} (${place}); ${old} leaves the cache")
    set(XSPE_${f}_MODELS ${l} CACHE STRING
        "${family} CPU models: src/isa/${family}/model/<model>.lisp, a list, in load order (the first keeps the names)"
        FORCE)
    unset(${old} CACHE)
endfunction()

# xspe_isa_with_models(<var> <family> <dir> <models> <files>...): FILES (a family's description as the build loads
# it) with the build's models' files (XSPE_<FAMILY>_MODEL_FILES) replaced by those of MODELS, where the first of
# them was: a test that pins the models it was written for, whatever the build's list
function(xspe_isa_with_models var family dir models)
    string(TOUPPER ${family} f)
    xspe_isa_model_files(want ${family} ${dir} "${models}")
    set(l)
    set(placed OFF)
    foreach(x ${ARGN})
        if(x IN_LIST XSPE_${f}_MODEL_FILES)
            if(NOT placed)
                list(APPEND l ${want})
                set(placed ON)
            endif()
        else()
            list(APPEND l ${x})
        endif()
    endforeach()
    if(NOT placed)
        message(FATAL_ERROR "xspe_isa_with_models: the files given hold none of XSPE_${f}_MODELS' files")
    endif()
    set(${var} ${l} PARENT_SCOPE)
endfunction()
