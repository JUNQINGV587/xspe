# SPDX-License-Identifier: GPL-3.0-or-later
# The VAX (src/isa/vax): gen/ against a fresh run of vaxgen.
set(vax_t ${CMAKE_CURRENT_LIST_DIR})

# the committed src/isa/vax/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET vaxgen)
    add_test(NAME vax_regen
        COMMAND ${CMAKE_COMMAND} -DVAXGEN=$<TARGET_FILE:vaxgen> "-DARGS=${XSPE_VAXGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vaxgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/vax/gen/opcodes.lisp -P ${vax_t}/regen.cmake)
endif()
