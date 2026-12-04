# SPDX-License-Identifier: GPL-3.0-or-later
# shgen: binutils' opcodes/sh-opc.h -> src/isa/sh/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils.
# The table is included as it is (bfd.h is ours, an empty one).
add_executable(shgen shgen.c)
target_include_directories(shgen PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${XSPE_BINUTILS_DIR}/opcodes)
target_compile_options(shgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
# the targets, NAME:binutils-arch-set: one per CPU model of src/isa/sh/model.
# Add a model's target here and regenerate.
set(XSPE_SHGEN_ARGS -v ${XSPE_BINUTILS_VERSION}
    -t sh1:sh1 -t sh2:sh2 -t sh3:sh3 -t sh4:sh4 CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(sh-regen
    COMMAND shgen ${XSPE_SHGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/sh/gen/opcodes.lisp
    COMMENT "Regenerating src/isa/sh/gen from binutils ${XSPE_BINUTILS_VERSION}")
