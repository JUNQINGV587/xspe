# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 3DS (src/sys/ctr), in a build of it (XSPE_MACHINE=ctr):
# - ctr_ipc_regen (XSPE_REGEN): the committed interface table (src/sys/ctr/ipc/gen/ifaces.lisp) against a fresh
#   run of tools/swipcgen --ctr on the .swipc files xspe keeps (cmake/ctr.cmake), with the Switch's regen.cmake.
if(XSPE_MACHINE STREQUAL "ctr" AND XSPE_REGEN AND TARGET swipcgen)
    add_test(NAME ctr_ipc_regen
        COMMAND ${CMAKE_COMMAND} -DSWIPCGEN=$<TARGET_FILE:swipcgen> "-DARGS=${XSPE_CTR_SWIPCGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ctr-swipcgen
            -DREF=${PROJECT_SOURCE_DIR}/src/sys/ctr/ipc/gen/ifaces.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/sys/horizon/regen.cmake)
endif()
