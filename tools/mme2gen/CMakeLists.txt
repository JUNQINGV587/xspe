# SPDX-License-Identifier: GPL-3.0-or-later
# mme2gen: Mesa's description of the Turing macro unit (src/nouveau/mme/mme_tu104.h and mme_tu104.c, [MESAMME])
# -> src/isa/mme2/gen/enc.lisp (committed). Built only with -DXSPE_REGEN=ON; it reads a Mesa checkout
# (XSPE_MESA_DIR) at the commit that enc.lisp names. The target mme2_gen rewrites the file; the test mme2_regen
# checks it, and mme2_sim runs mme2_sem's macros on Mesa's simulator (tests/isa/mme2).
add_executable(mme2gen mme2gen.c)
target_compile_options(mme2gen PRIVATE -std=c99 -Wall -Wextra)

set(XSPE_MESA_DIR "" CACHE PATH "a Mesa checkout, for the tests and generators that read Mesa (docs/refs.md)")
# the commit of the scarletnx/mesa fork that enc.lisp is made from
set(XSPE_MME2GEN_VERSION "scarletnx/mesa ddccd84425715d8b60525627bcd526800b863235" CACHE INTERNAL "")
if(XSPE_MESA_DIR)
    set(XSPE_MME2GEN_ARGS --root ${XSPE_MESA_DIR} --version ${XSPE_MME2GEN_VERSION} CACHE INTERNAL "")
    add_custom_target(mme2_gen
        COMMAND mme2gen -o ${PROJECT_SOURCE_DIR}/src/isa/mme2/gen/enc.lisp ${XSPE_MME2GEN_ARGS}
        COMMENT "Regenerating src/isa/mme2/gen/enc.lisp from Mesa (${XSPE_MME2GEN_VERSION})"
        VERBATIM)
endif()
