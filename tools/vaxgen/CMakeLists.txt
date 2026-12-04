# SPDX-License-Identifier: GPL-3.0-or-later
# vaxgen: binutils' include/opcode/vax.h -> src/isa/vax/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils.
# The table is included corrected by errata.cmake (vaxgen.c checks it).
include(${CMAKE_CURRENT_LIST_DIR}/errata.cmake)
xspe_vax_errata(${XSPE_BINUTILS_DIR}/include/opcode/vax.h ${CMAKE_CURRENT_BINARY_DIR}/include)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${XSPE_BINUTILS_DIR}/include/opcode/vax.h)
add_executable(vaxgen vaxgen.c)
target_include_directories(vaxgen BEFORE PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/include ${XSPE_BINUTILS_DIR}/include)
target_compile_options(vaxgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
set(XSPE_VAXGEN_ARGS -v ${XSPE_BINUTILS_VERSION} CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(vax-regen
    COMMAND vaxgen ${XSPE_VAXGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/vax/gen/opcodes.lisp
    COMMENT "Regenerating src/isa/vax/gen from binutils ${XSPE_BINUTILS_VERSION}")
