# SPDX-License-Identifier: GPL-3.0-or-later
# alphagen: binutils' opcodes/alpha-opc.c -> src/isa/alpha/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils.
# The table is compiled into the generator as it is (config.h and bfd.h are ours).
add_executable(alphagen alphagen.c ${XSPE_ALPHA_OPC})
target_include_directories(alphagen PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${XSPE_BINUTILS_DIR}/include)
target_compile_options(alphagen PRIVATE -Wall -Wextra)
set_source_files_properties(${XSPE_ALPHA_OPC} PROPERTIES COMPILE_OPTIONS "-w")

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
# the targets, NAME:EXT,...: one per CPU model of src/isa/alpha/model, with
# the extensions of its AMASK [AAH] (base, bwx, fix, cix, mvi). Add a
# model's target here and regenerate.
set(XSPE_ALPHAGEN_ARGS -v ${XSPE_BINUTILS_VERSION}
    -t ev4:base -t ev45:base -t ev5:base -t ev56:base,bwx -t pca56:base,bwx,mvi
    -t ev6:base,bwx,fix,mvi -t ev67:base,bwx,fix,cix,mvi -t ev68:base,bwx,fix,cix,mvi CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(alpha-regen
    COMMAND alphagen ${XSPE_ALPHAGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/alpha/gen/opcodes.lisp
    COMMENT "Regenerating src/isa/alpha/gen from binutils ${XSPE_BINUTILS_VERSION}")
