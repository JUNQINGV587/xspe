# SPDX-License-Identifier: GPL-3.0-or-later
# sm83gen: gbdev's gb-opcodes (Opcodes.json, CC0, facts only) -> src/isa/sm83/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the table.
add_executable(sm83gen sm83gen.c)
target_compile_options(sm83gen PRIVATE -Wall -Wextra)
# rewrite the committed file (then review and commit it)
add_custom_target(sm83-regen
    COMMAND sm83gen --json ${XSPE_GB_OPCODES} --sha256 ${XSPE_GB_OPCODES_SHA256} --version ${XSPE_GB_OPCODES_VERSION}
        -o ${PROJECT_SOURCE_DIR}/src/isa/sm83/gen/opcodes.lisp
    DEPENDS sm83gen
    COMMENT "Regenerating src/isa/sm83/gen from gb-opcodes ${XSPE_GB_OPCODES_VERSION}"
    VERBATIM)
