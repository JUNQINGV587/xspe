# SPDX-License-Identifier: GPL-3.0-or-later
# gbsm83gen: gbdev's gb-opcodes (Opcodes.json, CC0, facts only) -> src/isa/gbsm83/gen/opcodes.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the table.
add_executable(gbsm83gen gbsm83gen.c)
target_compile_options(gbsm83gen PRIVATE -Wall -Wextra)
# rewrite the committed file (then review and commit it)
add_custom_target(gbsm83-regen
    COMMAND gbsm83gen --json ${XSPE_GB_OPCODES} --sha256 ${XSPE_GB_OPCODES_SHA256} --version ${XSPE_GB_OPCODES_VERSION}
        -o ${PROJECT_SOURCE_DIR}/src/isa/gbsm83/gen/opcodes.lisp
    DEPENDS gbsm83gen
    COMMENT "Regenerating src/isa/gbsm83/gen from gb-opcodes ${XSPE_GB_OPCODES_VERSION}"
    VERBATIM)
