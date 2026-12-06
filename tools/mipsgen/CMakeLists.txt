# SPDX-License-Identifier: GPL-3.0-or-later
# mipsgen: binutils' opcodes/mips-opc.c (pspdev's, with the VFPU, and its vfpu.h) ->
# src/isa/mips/gen/opcodes.lisp. Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides them.
add_executable(mipsgen mipsgen.c)
target_compile_options(mipsgen PRIVATE -Wall -Wextra)

file(READ ${PROJECT_SOURCE_DIR}/cpmfile.json xspe_cpm_json)
string(JSON XSPE_BINUTILS_VERSION GET "${xspe_cpm_json}" binutils version)
string(JSON xspe_alx_version GET "${xspe_cpm_json}" binutils-allegrex-opc version)
string(SUBSTRING "${xspe_alx_version}" 0 8 xspe_alx_short)
# the targets, NAME:ISA-LEVEL[:binutils CPU flag]: one per CPU model of
# src/isa/mips/model (the PS1's R3000A is MIPS I; the PS2's R5900 is MIPS
# III with the EE's own instructions, INSN_5900; the PSP's Allegrex MIPS II
# with its own, INSN_ALLEGREX). Add a model's target here and regenerate.
set(XSPE_MIPSGEN_ARGS -v ${XSPE_BINUTILS_VERSION}+pspdev-allegrex-${xspe_alx_short}
    -t r3000a:1 -t r5900:3:INSN_5900 -t vr4300:3 -t allegrex:2:INSN_ALLEGREX -d ${XSPE_MIPS_VFPU_H} CACHE INTERNAL "")

# rewrite the committed file (then review and commit it)
add_custom_target(mips-regen
    COMMAND mipsgen ${XSPE_MIPSGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/mips/gen/opcodes.lisp ${XSPE_MIPS_OPC}
    COMMENT "Regenerating src/isa/mips/gen from binutils ${XSPE_BINUTILS_VERSION}")
