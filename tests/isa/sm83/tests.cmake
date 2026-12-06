# SPDX-License-Identifier: GPL-3.0-or-later
# The SM83's opcode table (src/isa/sm83/gen): the committed file against a fresh sm83gen run (REGEN mode only).
set(sm83_t ${CMAKE_CURRENT_LIST_DIR})
if(XSPE_REGEN AND TARGET sm83gen)
    add_test(NAME sm83_regen
        COMMAND ${CMAKE_COMMAND} -DSM83GEN=$<TARGET_FILE:sm83gen> -DJSON=${XSPE_GB_OPCODES}
            -DSHA=${XSPE_GB_OPCODES_SHA256} "-DVERSION=${XSPE_GB_OPCODES_VERSION}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/sm83_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/sm83/gen/opcodes.lisp
            -P ${sm83_t}/regen.cmake)
endif()
