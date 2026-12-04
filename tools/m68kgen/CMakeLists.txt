# SPDX-License-Identifier: GPL-3.0-or-later
# m68kgen: binutils' opcodes/m68k-opc.c -> src/isa/m68k/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides binutils.
# The table is compiled into the generator as it is (config.h is ours).
add_executable(m68kgen m68kgen.c ${XSPE_M68K_OPC})
target_include_directories(m68kgen PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${XSPE_BINUTILS_DIR}/include)
target_compile_options(m68kgen PRIVATE -Wall -Wextra)
set_source_files_properties(${XSPE_M68K_OPC} PROPERTIES COMPILE_OPTIONS "-w")

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
# the targets, NAME:binutils-arch-flags[:-fpu][:-mmu]: one per CPU model of
# src/isa/m68k/model. The 68020 and 68030 with their coprocessors (68881/
# 68882, 68851; the 68030's own MMU); the EC and LC parts without the units
# they lack. Add a model's target here and regenerate.
set(XSPE_M68KGEN_ARGS -v ${XSPE_BINUTILS_VERSION}
    -t m68000:m68000 -t m68008:m68000 -t m68010:m68010 -t m68ec020:m68020
    -t m68020:m68020,m68881,m68851 -t m68ec030:m68030:-mmu -t m68030:m68030,m68881
    -t m68ec040:m68040:-fpu:-mmu -t m68lc040:m68040:-fpu -t m68040:m68040
    -t m68ec060:m68060:-fpu:-mmu -t m68lc060:m68060:-fpu -t m68060:m68060
    -t cpu32:cpu32 -t scc68070:m68000 CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(m68k-regen
    COMMAND m68kgen ${XSPE_M68KGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/m68k/gen/opcodes.lisp
    COMMENT "Regenerating src/isa/m68k/gen from binutils ${XSPE_BINUTILS_VERSION}")
