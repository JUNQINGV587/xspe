# SPDX-License-Identifier: GPL-3.0-or-later
# ppcgen: binutils' opcodes/ppc-opc.c -> src/isa/ppc/gen/ps.lisp (the Gekko's paired singles).
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils. The table is
# compiled as it is (config.h is ours, an empty one) and linked into the generator.
add_executable(ppcgen ppcgen.c ${XSPE_BINUTILS_DIR}/opcodes/ppc-opc.c)
target_include_directories(ppcgen PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${XSPE_BINUTILS_DIR}/include)
set_source_files_properties(ppcgen.c PROPERTIES COMPILE_OPTIONS "-Wall;-Wextra")

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
set(XSPE_PPCGEN_ARGS -v ${XSPE_BINUTILS_VERSION} CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(ppc-regen
    COMMAND ppcgen ${XSPE_PPCGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/ppc/gen/ps.lisp
    COMMENT "Regenerating src/isa/ppc/gen from binutils ${XSPE_BINUTILS_VERSION}")
