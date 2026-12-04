# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's tables, made from a ScarletNX tree and committed (docs/design.md, "Tables of another project"):
#   src/sys/vita/gen/nid.lisp   the system functions by NID, their names and arguments (tools/vnidgen), from
#                               src/vita/hle/*.hook
# A build reads the committed file and needs no ScarletNX tree. It is made again only on request: with
# -DXSPE_REGEN=ON and -DXSPE_SCARLETNX_DIR=<a ScarletNX checkout> (cmake/horizon.cmake), the target vita_nid_gen
# rewrites it and the test vita_nid_regen checks it.
set(XSPE_VITA_NID_LISP ${PROJECT_SOURCE_DIR}/src/sys/vita/gen/nid.lisp)
if(XSPE_REGEN AND XSPE_SCARLETNX_DIR)
    file(GLOB XSPE_VITA_HOOKS ${XSPE_SCARLETNX_DIR}/src/vita/hle/*.hook)
    if(NOT XSPE_VITA_HOOKS)
        message(FATAL_ERROR "XSPE_SCARLETNX_DIR=${XSPE_SCARLETNX_DIR}: no src/vita/hle/*.hook")
    endif()
    list(SORT XSPE_VITA_HOOKS)
    add_subdirectory(${PROJECT_SOURCE_DIR}/tools/vnidgen)
    set(XSPE_VNIDGEN_ARGS ${XSPE_VITA_HOOKS} CACHE INTERNAL "")
    add_custom_target(vita_nid_gen
        COMMAND vnidgen --out ${XSPE_VITA_NID_LISP} ${XSPE_VNIDGEN_ARGS}
        COMMENT "vnidgen: src/sys/vita/gen/nid.lisp from ScarletNX's src/vita/hle/*.hook"
        VERBATIM)
endif()
