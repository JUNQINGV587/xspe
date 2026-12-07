# SPDX-License-Identifier: GPL-3.0-or-later
find_path(CTIL_VULKAN_INCLUDE vulkan/vulkan.h HINTS "$ENV{VULKAN_SDK}/Include")
if(WIN32)
    find_library(CTIL_VULKAN_LIB NAMES vulkan-1 vulkan HINTS "$ENV{VULKAN_SDK}/Lib")
else()
    find_library(CTIL_VULKAN_LIB vulkan)
endif()
find_program(CTIL_GLSLANG glslangValidator)
find_program(CTIL_GLSLC glslc)

set(ctil_stoke_spv_deps)
if(CTIL_VULKAN_INCLUDE AND CTIL_VULKAN_LIB AND (CTIL_GLSLANG OR CTIL_GLSLC))
    set(CTIL_STOKE_SPV "${CMAKE_CURRENT_BINARY_DIR}/stoke.spv" CACHE INTERNAL "Compiled STOKE compute SPIR-V")
    set(CTIL_STOKE_SPV_H "${CMAKE_CURRENT_BINARY_DIR}/stoke_spv.h" CACHE INTERNAL "Compiled STOKE SPIR-V header")
    set(CTIL_STOKE_SPV_DIR "${CMAKE_CURRENT_BINARY_DIR}" CACHE INTERNAL "Directory of stoke_spv.h")
    set(CTIL_STOKE_HAVE_VULKAN ON CACHE INTERNAL "ctil STOKE Vulkan GPU backend enabled")
    add_custom_command(
        OUTPUT ${CTIL_STOKE_SPV} ${CTIL_STOKE_SPV_H}
        COMMAND ${CMAKE_COMMAND}
            -DGLSLANG=${CTIL_GLSLANG}
            -DGLSLC=${CTIL_GLSLC}
            -DIN_COMP=${CMAKE_CURRENT_SOURCE_DIR}/src/stoke.comp
            -DOUT_SPV=${CTIL_STOKE_SPV}
            -DOUT_H=${CTIL_STOKE_SPV_H}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/stoke_spv.cmake
        DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/stoke.comp ${CMAKE_CURRENT_SOURCE_DIR}/stoke_spv.cmake
        COMMENT "ctil: compiling STOKE Vulkan compute shader (stoke.comp -> SPIR-V)"
        VERBATIM)
    add_custom_target(ctil_stoke_spv_gen DEPENDS ${CTIL_STOKE_SPV} ${CTIL_STOKE_SPV_H})
    set(ctil_stoke_spv_deps ${CTIL_STOKE_SPV_H})
    message(STATUS "ctil STOKE Vulkan backend: ON (headers=${CTIL_VULKAN_INCLUDE}, lib=${CTIL_VULKAN_LIB})")
else()
    set(CTIL_STOKE_HAVE_VULKAN OFF CACHE INTERNAL "ctil STOKE Vulkan GPU backend enabled")
    message(STATUS "ctil STOKE Vulkan backend: OFF (CTIL_VULKAN_INCLUDE=${CTIL_VULKAN_INCLUDE}, CTIL_VULKAN_LIB=${CTIL_VULKAN_LIB}, CTIL_GLSLANG=${CTIL_GLSLANG}, CTIL_GLSLC=${CTIL_GLSLC})")
endif()

# Every source but the one that says where the tree's Lisp files are (src/paths.c), compiled once: ctil is
# these and its paths, and ctil_moved the same ctil with the Lisp files somewhere else, as another tree's
# ctil is (eval_digest, eval_runcache: a cache serves both)
add_library(ctil_objs OBJECT
    src/main.c
    src/obj.c
    src/ival.c
    src/reader.c
    src/print.c
    src/eval.c
    src/builtin.c
    src/lower.c
    src/sat.c
    src/mca.c
    src/feg.c
    src/fuse.c
    src/rules.c
    src/poly.c
    src/region.c
    src/holes.c
    src/stoke.c
    src/stoke_vk.c
    src/egraph.c
    src/engine.c
    src/synth.c src/blast.c
    src/worker.c
    src/digest.c
    src/runcache.c
    ${ctil_stoke_spv_deps})
target_compile_options(ctil_objs PRIVATE -Wall -Wextra -Wno-unused-parameter)
if(CTIL_STOKE_HAVE_VULKAN)
    target_compile_definitions(ctil_objs PRIVATE CTIL_HAVE_VULKAN=1)
    target_include_directories(ctil_objs PRIVATE ${CTIL_VULKAN_INCLUDE} ${CTIL_STOKE_SPV_DIR})
    add_dependencies(ctil_objs ctil_stoke_spv_gen)
endif()
# ctil_program(name dir engines): the ctil that loads DIR's prelude.lisp and clsyms.lisp first, with the
# engines of the object library ENGINES
function(ctil_program name dir engines)
    add_executable(${name} $<TARGET_OBJECTS:ctil_objs> $<TARGET_OBJECTS:${engines}> src/paths.c)
    target_compile_options(${name} PRIVATE -Wall -Wextra)
    target_compile_definitions(${name} PRIVATE CTIL_PRELUDE="${dir}/prelude.lisp" CTIL_CLSYMS="${dir}/clsyms.lisp")
    if(WIN32)
        # Match POSIX 8 MiB default stack; Windows defaults to 1 MiB, which
        # overflows during deep recursive tree-cover searches (e.g. SPU FREST).
        if(MSVC)
            target_link_options(${name} PRIVATE /STACK:8388608)
        else()
            target_link_options(${name} PRIVATE -Wl,--stack,8388608)
        endif()
    else()
        target_link_libraries(${name} PRIVATE m)
    endif()
    if(CTIL_STOKE_HAVE_VULKAN)
        target_link_libraries(${name} PRIVATE ${CTIL_VULKAN_LIB})
    endif()
endfunction()

# The engines (docs/ctil.md, "Engines"): ctil's own parts written in the static subset, which ctil lowers into
# itself. ctil1 has none and lowers them into ctil2; ctil2 lowers them into ctil, the one every other step runs
# (an unoptimised ctil is molasses to run, so ctil gives itself its own optimisations). Each engine: its
# name, the C prefix of its lowered code and the Lisp files it is lowered from, in load order.
set(ctil_engines egcore)
set(ctil_engine_prefix_egcore egc)
set(ctil_engine_lisp_egcore
    ${PROJECT_SOURCE_DIR}/src/core/package.lisp
    ${PROJECT_SOURCE_DIR}/src/core/types.lisp
    ${PROJECT_SOURCE_DIR}/src/core/host.lisp
    ${PROJECT_SOURCE_DIR}/src/isel/package.lisp
    ${PROJECT_SOURCE_DIR}/src/isel/egcore.lisp)
add_library(ctil_engines1 OBJECT src/engines0.c)
ctil_program(ctil1 ${CMAKE_CURRENT_SOURCE_DIR}/lisp ctil_engines1)
set(ctil_engines_list "")
set(ctil_engines_decl "")
foreach(engine ${ctil_engines})
    string(APPEND ctil_engines_decl "extern const struct ctil_engine ctil_engine_${engine};\n")
    string(APPEND ctil_engines_list "&ctil_engine_${engine}, ")
endforeach()
file(CONFIGURE OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/engines.c CONTENT
    "/* Generated by tools/ctil/CMakeLists.txt: the engines of ctil's second and third stages. */\n#include \"engine.h\"\n\n${ctil_engines_decl}\nconst struct ctil_engine *const ctil_engines[] = {${ctil_engines_list}0};\n")
# ctil_stage(n lowerer): the engines' C as LOWERER lowers them, the object library ctil_engines<n>
function(ctil_stage n lowerer)
    set(sources ${CMAKE_CURRENT_BINARY_DIR}/engines.c)
    foreach(engine ${ctil_engines})
        set(c ${CMAKE_CURRENT_BINARY_DIR}/engine-${engine}-${n}.c)
        add_custom_command(OUTPUT ${c}
            COMMAND $<TARGET_FILE:${lowerer}> --emit ${c} --engine ${engine} --prefix ${ctil_engine_prefix_${engine}}
                ${ctil_engine_lisp_${engine}}
            DEPENDS ${lowerer} ${ctil_engine_lisp_${engine}} ${CMAKE_CURRENT_SOURCE_DIR}/lisp/prelude.lisp
                ${CMAKE_CURRENT_SOURCE_DIR}/lisp/clsyms.lisp
            COMMENT "ctil: engine ${engine} lowered by ${lowerer}, for stage ${n}"
            VERBATIM)
        # the lowered code's unused labels and the like, as a kit's (cmake/kit.cmake)
        set_source_files_properties(${c} PROPERTIES COMPILE_OPTIONS
            "-Wno-unused-variable;-Wno-unused-label;-Wno-unused-parameter;-Wno-unused-function;-Wno-unused-but-set-variable")
        list(APPEND sources ${c})
    endforeach()
    add_library(ctil_engines${n} OBJECT ${sources})
    target_include_directories(ctil_engines${n} PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src
        ${CMAKE_CURRENT_SOURCE_DIR}/resolute/common)
endfunction()
ctil_stage(2 ctil1)
ctil_program(ctil2 ${CMAKE_CURRENT_SOURCE_DIR}/lisp ctil_engines2)
ctil_stage(3 ctil2)
ctil_program(ctil ${CMAKE_CURRENT_SOURCE_DIR}/lisp ctil_engines3)
configure_file(lisp/prelude.lisp moved/prelude.lisp COPYONLY)
configure_file(lisp/clsyms.lisp moved/clsyms.lisp COPYONLY)
ctil_program(ctil_moved ${CMAKE_CURRENT_BINARY_DIR}/moved ctil_engines3)

if(XSPE_ENABLE_TESTING)
    # the engines as ctil1 and ctil2 lower them: the same C while the lowering itself uses no engine
    foreach(engine ${ctil_engines})
        add_test(NAME ctil_stages_${engine}
            COMMAND ${CMAKE_COMMAND} -E compare_files ${CMAKE_CURRENT_BINARY_DIR}/engine-${engine}-2.c
                ${CMAKE_CURRENT_BINARY_DIR}/engine-${engine}-3.c)
    endforeach()

    # the value word's encoding (src/value.h, src/config.h): each range's ends and a stride both ways
    add_executable(ctil_value_test tests/value_test.c)
    add_test(NAME ctil_value COMMAND ctil_value_test)

    # a frame's hand-over to the display's thread (resolute/vulkan/handover.h): a put never waits for the display,
    # and the frames put while one is shown are one show
    find_package(Threads)
    if(Threads_FOUND)
        add_executable(present_handover_test ${PROJECT_SOURCE_DIR}/tests/present/handover_test.c)
        target_include_directories(present_handover_test PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/resolute/vulkan)
        target_link_libraries(present_handover_test PRIVATE Threads::Threads)
        add_test(NAME present_handover COMMAND present_handover_test)
    endif()
endif()
