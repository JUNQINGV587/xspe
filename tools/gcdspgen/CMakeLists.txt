# SPDX-License-Identifier: GPL-3.0-or-later
# gcdspgen: Duddie's GameCube DSP manual (its LaTeX source) -> src/isa/gcdsp/gen/opcodes.lisp, facts only.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the manual.
add_executable(gcdspgen gcdspgen.c)
target_compile_options(gcdspgen PRIVATE -Wall -Wextra)
# rewrite the committed file (then review and commit it)
add_custom_target(gcdsp-regen
    COMMAND gcdspgen --tex ${XSPE_GCDSP_TEX} --sha256 ${XSPE_GCDSP_SHA256} --version ${XSPE_GCDSP_VERSION}
        -o ${PROJECT_SOURCE_DIR}/src/isa/gcdsp/gen/opcodes.lisp
    DEPENDS gcdspgen
    COMMENT "Regenerating src/isa/gcdsp/gen from the GameCube DSP manual ${XSPE_GCDSP_VERSION}"
    VERBATIM)
