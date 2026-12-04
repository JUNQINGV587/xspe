# SPDX-License-Identifier: GPL-3.0-or-later
# The VAX (src/isa/vax): a program run by every model, evaluated and
# lowered to C, and gen/ against a fresh run of vaxgen.
set(vax_t ${CMAKE_CURRENT_LIST_DIR})

# a program assembled by vax-assemble, run by every model: evaluated and lowered to C
xspe_eval_test(vax_prog ${XSPE_CORE} ${XSPE_VAX} ${vax_t}/prog.lisp ${vax_t}/main.lisp)
xspe_lower_test(vax ${XSPE_CORE} ${XSPE_VAX} ${vax_t}/prog.lisp)

# the committed src/isa/vax/gen against a fresh run of the generator
if(XSPE_REGEN AND TARGET vaxgen)
    add_test(NAME vax_regen
        COMMAND ${CMAKE_COMMAND} -DVAXGEN=$<TARGET_FILE:vaxgen> "-DARGS=${XSPE_VAXGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/vaxgen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/vax/gen/opcodes.lisp -P ${vax_t}/regen.cmake)
endif()
