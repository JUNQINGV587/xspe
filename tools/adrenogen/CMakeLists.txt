# SPDX-License-Identifier: GPL-3.0-or-later
# adrenogen: Mesa's freedreno XML (the register database and ir3) -> src/isa/adreno/gen/{regs,ir3}.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides Mesa's release tarball (XSPE_MESA_DIR).
add_executable(adrenogen adrenogen.c ${PROJECT_SOURCE_DIR}/tools/xmlr/xmlr.c)
target_include_directories(adrenogen PRIVATE ${PROJECT_SOURCE_DIR}/tools/xmlr)
target_compile_options(adrenogen PRIVATE -Wall -Wextra)
set(XSPE_ADRENOGEN_ARGS --mesa ${XSPE_MESA_DIR} --version ${XSPE_MESA_VERSION} --sha512 ${XSPE_MESA_SHA512}
    CACHE INTERNAL "adrenogen's input")
# rewrite the committed files (then review and commit them)
add_custom_target(adreno-regen
    COMMAND adrenogen ${XSPE_ADRENOGEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/adreno/gen
    DEPENDS adrenogen
    COMMENT "Regenerating src/isa/adreno/gen from Mesa ${XSPE_MESA_VERSION}'s freedreno XML")
