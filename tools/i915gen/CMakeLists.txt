# SPDX-License-Identifier: GPL-3.0-or-later
# i915gen: Mesa's genxml and EU encodings -> src/isa/i915/gen/{structs,cmds,mmio,eu}.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides Mesa's release tarball (XSPE_MESA_DIR).
add_executable(i915gen i915gen.c ${PROJECT_SOURCE_DIR}/tools/xmlr/xmlr.c)
target_include_directories(i915gen PRIVATE ${PROJECT_SOURCE_DIR}/tools/xmlr)
target_compile_options(i915gen PRIVATE -Wall -Wextra)
set(XSPE_I915GEN_ARGS --mesa ${XSPE_MESA_DIR} --version ${XSPE_MESA_VERSION} --sha512 ${XSPE_MESA_SHA512}
    CACHE INTERNAL "i915gen's input")
# rewrite the committed files (then review and commit them)
add_custom_target(i915-regen
    COMMAND i915gen ${XSPE_I915GEN_ARGS} -o ${PROJECT_SOURCE_DIR}/src/isa/i915/gen
    DEPENDS i915gen
    COMMENT "Regenerating src/isa/i915/gen from Mesa ${XSPE_MESA_VERSION}'s genxml and EU encodings")
