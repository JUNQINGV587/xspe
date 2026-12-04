# SPDX-License-Identifier: GPL-3.0-or-later
# Metal 4 as an ISA: SDK registry tables, layouts, family models, and build-time limits.
set(mtl_dir ${CMAKE_CURRENT_LIST_DIR})

# Registry tables, descriptors, commands, formats, and layouts
xspe_eval_test(mtl_registry ${XSPE_CORE} ${XSPE_MTL} ${mtl_dir}/registry.lisp)

# Family models (apple7..apple11) and compile-time model/feature folding
xspe_eval_test(mtl_models ${XSPE_CORE}
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/package.lisp
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/model/apple7.lisp
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/model/apple8.lisp
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/model/apple9.lisp
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/model/apple10.lisp
    ${PROJECT_SOURCE_DIR}/src/isa/mtl/model/apple11.lisp
    ${mtl_dir}/models.lisp)

# Committed src/isa/mtl/gen against a fresh run of mtlgen and/or limits.cmake
if(XSPE_REGEN)
    if(TARGET mtlgen AND XSPE_MTL_SDK_HEADERS)
        add_test(NAME mtl_gen_fresh
            COMMAND ${CMAKE_COMMAND} -DMTLGEN=$<TARGET_FILE:mtlgen> "-DARGS=${XSPE_MTLGEN_ARGS}"
                -DHDRS=${XSPE_MTL_SDK_HEADERS} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mtlgen
                -DLIMITS=${PROJECT_SOURCE_DIR}/tools/mtlgen/limits.cmake
                -DREF=${PROJECT_SOURCE_DIR}/src/isa/mtl/gen -P ${mtl_dir}/regen.cmake)
    endif()
    add_test(NAME mtl_limits_gen_fresh
        COMMAND ${CMAKE_COMMAND} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mtllimgen
            -DLIMITS=${PROJECT_SOURCE_DIR}/tools/mtlgen/limits.cmake
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/mtl/gen -P ${mtl_dir}/regen.cmake)
endif()

# C value struct layouts against the Objective-C compiler and real <Metal/Metal.h>
if(APPLE)
    if(NOT XSPE_MTL_SDK_HEADERS)
        execute_process(COMMAND xcrun --show-sdk-path
            OUTPUT_VARIABLE xspe_mtl_test_sdk OUTPUT_STRIP_TRAILING_WHITESPACE
            RESULT_VARIABLE xspe_mtl_test_rc ERROR_QUIET)
        if(xspe_mtl_test_rc EQUAL 0 AND EXISTS "${xspe_mtl_test_sdk}/System/Library/Frameworks/Metal.framework/Headers/Metal.h")
            set(XSPE_MTL_SDK_HEADERS "${xspe_mtl_test_sdk}/System/Library/Frameworks/Metal.framework/Headers")
        endif()
    endif()
    if(XSPE_MTL_SDK_HEADERS)
        add_test(NAME mtl_layout
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
                "-DINPUT=${XSPE_CORE};${XSPE_MTL};${mtl_dir}/layout.lisp"
                -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mtllayout -P ${mtl_dir}/layout.cmake)
    endif()
endif()

# Build-time limits (XSPE_MTL_LIMITS): load, fold to C constants and mtllimits.h,
# device compliance, and pinned apple7 spec baseline
function(mtl_limits_test name part)
    add_test(NAME ${name}
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${XSPE_PREFIX} ${XSPE_CC_ARG}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DGEN=${XSPE_GEN_DIR} -DT=${mtl_dir}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mtllimits "-DLISP=${XSPE_CORE};${XSPE_MTL}" -DPART=${part}
            -DSPEC=${PROJECT_SOURCE_DIR}/src/isa/mtl/gen/limits.lisp
            -DFORMATS=${PROJECT_SOURCE_DIR}/src/isa/mtl/gen/formats.lisp
            -DMTLDEVICE=${PROJECT_SOURCE_DIR}/cmake/mtldevice.cmake
            -DEXPECTED=${XSPE_GOLDEN_DIR}/${name}.out ${xspe_golden_args} -P ${mtl_dir}/limits.cmake)
endfunction()
mtl_limits_test(mtl_limits load)
mtl_limits_test(mtl_limits_fold fold)
mtl_limits_test(mtl_limits_spec spec)
set_tests_properties(mtl_limits_spec PROPERTIES LABELS golden)
if(XSPE_MTL_LIMITS STREQUAL "device")
    mtl_limits_test(mtl_limits_device device)
endif()
