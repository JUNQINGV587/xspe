# SPDX-License-Identifier: GPL-3.0-or-later
# The GameCube DSP's encodings (src/isa/gcdsp/gen): the committed file against a fresh run of gcdspgen.
set(gcdsp_t ${CMAKE_CURRENT_LIST_DIR})

# the committed src/isa/gcdsp/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET gcdspgen)
    add_test(NAME gcdsp_regen
        COMMAND ${CMAKE_COMMAND} -DGCDSPGEN=$<TARGET_FILE:gcdspgen> -DTEX=${XSPE_GCDSP_TEX}
            -DSHA=${XSPE_GCDSP_SHA256} "-DVERSION=${XSPE_GCDSP_VERSION}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/gcdsp_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/gcdsp/gen/opcodes.lisp
            -P ${gcdsp_t}/regen.cmake)
endif()
