# SPDX-License-Identifier: GPL-3.0-or-later
# The 3DS's IPC interfaces (src/sys/ctr/ipc/gen/ifaces.lisp), committed as the ISAs' gen/ files are: tools/swipcgen
# --ctr makes them from ScarletNX's CTR .swipc files, of which xspe keeps copies as they are (src/sys/ctr/service,
# docs/refs.md [SCARLETNX]), so no ScarletNX tree is needed. The target ctr_ipc_gen rewrites the file; with
# XSPE_REGEN the test ctr_ipc_regen (tests/sys/ctr/tests.cmake) checks it.
if(XSPE_MACHINE STREQUAL "ctr")
    if(NOT TARGET swipcgen)
        add_subdirectory(${PROJECT_SOURCE_DIR}/tools/swipcgen)
    endif()
    set(XSPE_CTR_SWIPCGEN_ARGS --ctr --root ${PROJECT_SOURCE_DIR}/src
        sys/ctr/service/srv.swipc sys/ctr/service/apt.swipc sys/ctr/service/fs.swipc sys/ctr/service/file.swipc
        sys/ctr/service/hid.swipc sys/ctr/service/irrst.swipc sys/ctr/service/ptm.swipc CACHE INTERNAL "")
    add_custom_target(ctr_ipc_gen
        COMMAND swipcgen -o ${PROJECT_SOURCE_DIR}/src/sys/ctr/ipc/gen/ifaces.lisp ${XSPE_CTR_SWIPCGEN_ARGS}
        COMMENT "swipcgen --ctr: src/sys/ctr/ipc/gen/ifaces.lisp from the CTR .swipc files"
        VERBATIM)
endif()
