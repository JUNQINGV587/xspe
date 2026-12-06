# SPDX-License-Identifier: GPL-3.0-or-later
# The Switch's GPU (GM20B) as its host sees it (src/isa/maxwell/README.md):
# the GPFIFO and pushbuffer formats, the GPU's address space, the host1x
# syncpoints and the channels' numbers, the channels' puller, and the
# engines' methods (3D with its macro unit, src/isa/mme; compute, inline to
# memory, 2D, copy). dispatch.lisp comes after every file that defines
# methods. gen/methods.lisp (the classes' methods, from NVIDIA's
# open-gpu-doc), gen/qmd.lisp (the compute launch descriptor's fields),
# gen/tex.lisp (the texture header's and the sampler's fields), gen/sph.lisp (the shader program header's),
# gen/formats.lisp (the formats and their blocks) and gen/gmmu.lisp (the
# GMMU's entries, from nvgpu) are made by tools/mxgen and committed
# (tools/mxgen/CMakeLists.txt). params.lisp has the bounds the build fixes.
#
# XSPE_MAXWELL_MODEL: the GPU model the build loads (model/<name>.lisp, a core
# defmodel): gm20b (the Switch's, the default) or ga10f (the Switch 2's
# Ampere; src/sys/ounce/machine.cmake sets it). The model names its class
# tables (:methods, gen/<name>.lisp), its compute launch descriptor (:qmd,
# gen/<name>.lisp) and the 3D engine's macro unit (:macro, macro-<name>.lisp:
# mme, the GM20B's on src/isa/mme, or mme2, the GA10F's on src/isa/mme2; the
# build loads that ISA before this one); the other files are every model's. XSPE_MAXWELL_GM20B
# and XSPE_MAXWELL_GA10F are each model's files, whatever the build loads: a
# test names the model it is written for.
file(GLOB xspe_maxwell_models RELATIVE ${CMAKE_CURRENT_LIST_DIR}/model ${CMAKE_CURRENT_LIST_DIR}/model/*.lisp)
list(TRANSFORM xspe_maxwell_models REPLACE "\\.lisp$" "")
set(XSPE_MAXWELL_MODEL gm20b CACHE STRING "Maxwell GPU model: src/isa/maxwell/model/<model>.lisp (gm20b, ga10f)")
set_property(CACHE XSPE_MAXWELL_MODEL PROPERTY STRINGS ${xspe_maxwell_models})
if(NOT XSPE_MAXWELL_MODEL IN_LIST xspe_maxwell_models)
    message(FATAL_ERROR "XSPE_MAXWELL_MODEL=${XSPE_MAXWELL_MODEL}: no such model (${xspe_maxwell_models})")
endif()
foreach(m ${xspe_maxwell_models})
    # the model's tables: its :methods and :qmd (gen/<name>.lisp)
    foreach(p methods qmd macro)
        file(STRINGS ${CMAKE_CURRENT_LIST_DIR}/model/${m}.lisp xspe_mx_${p} REGEX ":${p} :[a-z0-9]+")
        # the first match (a table can have the key's name, :methods :methods)
        string(REGEX MATCH ":${p} :[a-z0-9]+" xspe_mx_${p} "${xspe_mx_${p}}")
        string(REPLACE ":${p} :" "" xspe_mx_${p} "${xspe_mx_${p}}")
        if(p STREQUAL "macro")
            set(f macro-${xspe_mx_${p}}.lisp)
        else()
            set(f gen/${xspe_mx_${p}}.lisp)
        endif()
        if(NOT xspe_mx_${p} OR NOT EXISTS ${CMAKE_CURRENT_LIST_DIR}/${f})
            message(FATAL_ERROR "the Maxwell model ${m} names :${p} ${f}, which is not there")
        endif()
    endforeach()
    string(TOUPPER ${m} M)
    set(XSPE_MAXWELL_${M}
        ${CMAKE_CURRENT_LIST_DIR}/package.lisp
        ${CMAKE_CURRENT_LIST_DIR}/model/${m}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/host.lisp
        ${CMAKE_CURRENT_LIST_DIR}/params.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/gmmu.lisp
        ${CMAKE_CURRENT_LIST_DIR}/mmu.lisp
        ${CMAKE_CURRENT_LIST_DIR}/syncpt.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gob.lisp
        ${CMAKE_CURRENT_LIST_DIR}/fmtdef.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/formats.lisp
        ${CMAKE_CURRENT_LIST_DIR}/format.lisp
        ${CMAKE_CURRENT_LIST_DIR}/puller.lisp
        ${CMAKE_CURRENT_LIST_DIR}/regs.lisp
        ${CMAKE_CURRENT_LIST_DIR}/defmx.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/${xspe_mx_methods}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/${xspe_mx_qmd}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/tex.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen/sph.lisp
        ${CMAKE_CURRENT_LIST_DIR}/fmtgfx.lisp
        ${CMAKE_CURRENT_LIST_DIR}/upload.lisp
        ${CMAKE_CURRENT_LIST_DIR}/m3d.lisp
        ${CMAKE_CURRENT_LIST_DIR}/macro-${xspe_mx_macro}.lisp
        ${CMAKE_CURRENT_LIST_DIR}/cbuf.lisp
        ${CMAKE_CURRENT_LIST_DIR}/draw.lisp
        ${CMAKE_CURRENT_LIST_DIR}/tex.lisp
        ${CMAKE_CURRENT_LIST_DIR}/sph.lisp
        ${CMAKE_CURRENT_LIST_DIR}/blit.lisp
        ${CMAKE_CURRENT_LIST_DIR}/compute.lisp
        ${CMAKE_CURRENT_LIST_DIR}/dma.lisp
        ${CMAKE_CURRENT_LIST_DIR}/dispatch.lisp)
endforeach()
string(TOUPPER ${XSPE_MAXWELL_MODEL} M)
# the model's macro unit is an ISA of its own, which the machine loads before this one
file(STRINGS ${CMAKE_CURRENT_LIST_DIR}/model/${XSPE_MAXWELL_MODEL}.lisp xspe_mx_macro REGEX ":macro :[a-z0-9]+")
string(REGEX REPLACE ".*:macro :([a-z0-9]+).*" "\\1" xspe_mx_macro "${xspe_mx_macro}")
if("maxwell" IN_LIST XSPE_GUESTS AND NOT xspe_mx_macro IN_LIST XSPE_GUESTS)
    message(FATAL_ERROR "the Maxwell model ${XSPE_MAXWELL_MODEL} runs its macros on src/isa/${xspe_mx_macro}: "
        "XSPE_GUESTS (${XSPE_GUESTS}) must have ${xspe_mx_macro} before maxwell")
endif()
list(APPEND XSPE_LISP ${XSPE_MAXWELL_${M}})
