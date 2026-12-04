# SPDX-License-Identifier: GPL-3.0-or-later
# mtlgen: Apple Metal SDK headers -> src/isa/mtl/gen/*.lisp.
# Built only with -DXSPE_REGEN=ON. mtl_limits_gen runs cross-platform from
# pinned Metal Feature Set Tables [MTLFST]; mtl_gen requires macOS SDK headers
# [MTLSDK].
add_executable(mtlgen mtlgen.c)
target_compile_options(mtlgen PRIVATE -Wall -Wextra -Werror)

if(APPLE)
    execute_process(COMMAND xcrun --show-sdk-path
        OUTPUT_VARIABLE xspe_mtl_sdk_path OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE xspe_mtl_sdk_rc ERROR_QUIET)
    if(xspe_mtl_sdk_rc EQUAL 0 AND EXISTS "${xspe_mtl_sdk_path}/System/Library/Frameworks/Metal.framework/Headers/Metal.h")
        set(XSPE_MTL_SDK_HEADERS "${xspe_mtl_sdk_path}/System/Library/Frameworks/Metal.framework/Headers"
            CACHE PATH "Apple Metal framework Headers directory for mtlgen")
    endif()
    execute_process(COMMAND xcrun --show-sdk-version
        OUTPUT_VARIABLE xspe_mtl_sdk_ver OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE xspe_mtl_ver_rc ERROR_QUIET)
    execute_process(COMMAND xcrun --show-sdk-build-version
        OUTPUT_VARIABLE xspe_mtl_sdk_bld OUTPUT_STRIP_TRAILING_WHITESPACE
        RESULT_VARIABLE xspe_mtl_bld_rc ERROR_QUIET)
    if(xspe_mtl_ver_rc EQUAL 0)
        set(XSPE_MTL_SDK_VERSION "${xspe_mtl_sdk_ver}" CACHE INTERNAL "")
    else()
        set(XSPE_MTL_SDK_VERSION "unknown" CACHE INTERNAL "")
    endif()
    if(xspe_mtl_bld_rc EQUAL 0)
        set(XSPE_MTL_SDK_BUILD "${xspe_mtl_sdk_bld}" CACHE INTERNAL "")
    else()
        set(XSPE_MTL_SDK_BUILD "unknown" CACHE INTERNAL "")
    endif()
    set(XSPE_MTLGEN_ARGS -v ${XSPE_MTL_SDK_VERSION} -b ${XSPE_MTL_SDK_BUILD} CACHE INTERNAL "")
    if(XSPE_MTL_SDK_HEADERS AND EXISTS "${XSPE_MTL_SDK_HEADERS}/Metal.h")
        add_custom_target(mtl_gen
            COMMAND mtlgen ${XSPE_MTLGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/mtl/gen ${XSPE_MTL_SDK_HEADERS}
            COMMENT "Regenerating src/isa/mtl/gen from macOS SDK ${XSPE_MTL_SDK_VERSION} (${XSPE_MTL_SDK_BUILD})")
    endif()
endif()

add_custom_target(mtl_limits_gen
    COMMAND ${CMAKE_COMMAND} -DOUT_DIR=${PROJECT_SOURCE_DIR}/src/isa/mtl/gen
        -P ${CMAKE_CURRENT_SOURCE_DIR}/limits.cmake
    COMMENT "Regenerating src/isa/mtl/gen/limits.lisp and formats.lisp from [MTLFST]")
