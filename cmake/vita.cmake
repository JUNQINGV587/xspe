# SPDX-License-Identifier: GPL-3.0-or-later
# The PS Vita's tables, generated at build time from a ScarletNX tree (docs/design.md, "Tables of another project":
# not pinned to a ScarletNX commit, and the output not committed). XSPE_SCARLETNX_DIR (cmake/horizon.cmake) names it:
#   <build>/gen/vitanid.lisp   the system functions by NID, their names and arguments (tools/vnidgen), from
#                              src/vita/hle/*.hook
# The Vita (XSPE_MACHINE=vita) needs it; another build leaves the table and its tests out.
set(XSPE_VITA_NID_LISP)
if(XSPE_SCARLETNX_DIR)
    file(GLOB XSPE_VITA_HOOKS ${XSPE_SCARLETNX_DIR}/src/vita/hle/*.hook)
    if(NOT XSPE_VITA_HOOKS)
        message(FATAL_ERROR "XSPE_SCARLETNX_DIR=${XSPE_SCARLETNX_DIR}: no src/vita/hle/*.hook")
    endif()
    add_subdirectory(${PROJECT_SOURCE_DIR}/tools/vnidgen)
    set(XSPE_VITA_NID_LISP ${XSPE_GEN_DIR}/vitanid.lisp)
    add_custom_command(OUTPUT ${XSPE_VITA_NID_LISP}
        COMMAND vnidgen --out ${XSPE_VITA_NID_LISP} ${XSPE_VITA_HOOKS}
        DEPENDS vnidgen ${XSPE_VITA_HOOKS}
        COMMENT "vnidgen: the Vita's NID table from ScarletNX's src/vita/hle/*.hook"
        VERBATIM)
    add_custom_target(vita_nid ALL DEPENDS ${XSPE_VITA_NID_LISP})
elseif(XSPE_MACHINE STREQUAL "vita")
    message(FATAL_ERROR "XSPE_MACHINE=vita needs -DXSPE_SCARLETNX_DIR=<a ScarletNX checkout>: its NID table is generated from it")
endif()
