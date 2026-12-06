# SPDX-License-Identifier: GPL-3.0-or-later
# The Xbox's kernel exports, made from an nxdk tree and committed (docs/design.md, "Tables of another project"):
#   src/sys/xbox/kernel/gen/exports.lisp   xboxkrnl.exe's exports by ordinal (tools/xkgen), from nxdk's
#                                          lib/xboxkrnl/xboxkrnl.exe.def ([NXDK], CC0-1.0)
# A build reads the committed file and needs no nxdk tree. It is made again only on request: with
# -DXSPE_REGEN=ON and -DXSPE_NXDK_DIR=<an nxdk checkout>, the target xbox_krnl_gen rewrites it and the test
# xbox_krnl_regen checks it.
set(XSPE_NXDK_DIR "" CACHE PATH "an nxdk checkout: with XSPE_REGEN, the input of src/sys/xbox/kernel/gen/exports.lisp")
set(XSPE_XBOX_EXPORTS_LISP ${PROJECT_SOURCE_DIR}/src/sys/xbox/kernel/gen/exports.lisp)
if(XSPE_REGEN AND XSPE_NXDK_DIR)
    set(xspe_nxdk_def ${XSPE_NXDK_DIR}/lib/xboxkrnl/xboxkrnl.exe.def)
    if(NOT EXISTS ${xspe_nxdk_def})
        message(FATAL_ERROR "XSPE_NXDK_DIR=${XSPE_NXDK_DIR}: no lib/xboxkrnl/xboxkrnl.exe.def")
    endif()
    execute_process(COMMAND git -C ${XSPE_NXDK_DIR} rev-parse HEAD OUTPUT_VARIABLE xspe_nxdk_rev
        OUTPUT_STRIP_TRAILING_WHITESPACE RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        set(xspe_nxdk_rev "an nxdk tree of no git commit")
    else()
        set(xspe_nxdk_rev "commit ${xspe_nxdk_rev}")
    endif()
    add_subdirectory(${PROJECT_SOURCE_DIR}/tools/xkgen)
    set(XSPE_XKGEN_ARGS --from "${xspe_nxdk_rev}" ${xspe_nxdk_def} CACHE INTERNAL "")
    add_custom_target(xbox_krnl_gen
        COMMAND xkgen --out ${XSPE_XBOX_EXPORTS_LISP} ${XSPE_XKGEN_ARGS}
        COMMENT "xkgen: src/sys/xbox/kernel/gen/exports.lisp from nxdk's xboxkrnl.exe.def"
        VERBATIM)
endif()
