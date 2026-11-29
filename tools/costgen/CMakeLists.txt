# SPDX-License-Identifier: GPL-3.0-or-later
# costgen: ucas's cost models -> src/target/x86/cost/*.lisp, src/target/spirv/cost/gt1030.lisp.
# Built only with -DLPS3_REGEN=ON -DLPS3_UCAS_DIR=<a ucas checkout>: it compiles ucas's
# src/x86data.c in and reads src/parse.c, src/model.c and tests/gt1030/results (docs/cost.md).
set(LPS3_UCAS_SRC ${LPS3_UCAS_DIR}/src)
foreach(f x86data.c x86.h ucas.h parse.c model.c)
    if(NOT EXISTS ${LPS3_UCAS_SRC}/${f})
        message(FATAL_ERROR "LPS3_UCAS_DIR=${LPS3_UCAS_DIR}: no src/${f}")
    endif()
endforeach()
execute_process(COMMAND git -C ${LPS3_UCAS_DIR} rev-parse --short HEAD
    OUTPUT_VARIABLE lps3_ucas_commit OUTPUT_STRIP_TRAILING_WHITESPACE RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "LPS3_UCAS_DIR=${LPS3_UCAS_DIR} is not a git checkout")
endif()
set(LPS3_UCAS_COMMIT ${lps3_ucas_commit} CACHE INTERNAL "the ucas commit the cost models come from")
message(STATUS "ucas: ${LPS3_UCAS_DIR} at ${LPS3_UCAS_COMMIT}")

add_executable(costgen costgen.c ${LPS3_UCAS_SRC}/x86data.c)
target_include_directories(costgen PRIVATE ${LPS3_UCAS_SRC})
target_compile_options(costgen PRIVATE -Wall -Wextra)
# ucas's file, compiled as it is: a '/*' inside one of its comments
set_source_files_properties(${LPS3_UCAS_SRC}/x86data.c PROPERTIES COMPILE_OPTIONS "-Wno-comment")
target_link_libraries(costgen PRIVATE m)
set(LPS3_COSTGEN_ARGS -u ${LPS3_UCAS_DIR} -c ${LPS3_UCAS_COMMIT} CACHE INTERNAL "")

# rewrite the committed files (then review and commit them)
add_custom_target(cost_gen
    COMMAND costgen ${LPS3_COSTGEN_ARGS} --x86 ${PROJECT_SOURCE_DIR}/src/target/x86/cost
        --spirv ${PROJECT_SOURCE_DIR}/src/target/spirv/cost
    COMMENT "Regenerating the cost models from ucas ${LPS3_UCAS_COMMIT}")
