# SPDX-License-Identifier: GPL-3.0-or-later
# pspgen: pspsdk's src/user/pspkerror.h (BSD-3-Clause) -> src/sys/psp/gen/sce.lisp, the PSP kernel's error
# codes. Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake fetches pspsdk.
add_executable(pspgen pspgen.c)
target_compile_options(pspgen PRIVATE -Wall -Wextra)
# rewrite the committed file (then review and commit it)
add_custom_target(psp-regen
    COMMAND pspgen -v ${XSPE_PSPSDK_VERSION} -o ${PROJECT_SOURCE_DIR}/src/sys/psp/gen/sce.lisp
        ${XSPE_PSPSDK_DIR}/src/user/pspkerror.h
    DEPENDS pspgen
    COMMENT "Regenerating src/sys/psp/gen/sce.lisp from pspsdk ${XSPE_PSPSDK_VERSION}"
    VERBATIM)
