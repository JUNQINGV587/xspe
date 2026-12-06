# SPDX-License-Identifier: GPL-3.0-or-later
# vfpugen: PPSSPP's Core/MIPS/MIPSVFPUUtils.cpp (GPL-2.0-or-later; its coefficient arrays alone) ->
# src/isa/mips/gen/vfputab.lisp. Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the file.
add_executable(vfpugen vfpugen.c)
target_compile_options(vfpugen PRIVATE -Wall -Wextra)
# rewrite the committed file (then review and commit it)
add_custom_target(vfpu-regen
    COMMAND vfpugen -v ${XSPE_PPSSPP_VFPU_VERSION} -o ${PROJECT_SOURCE_DIR}/src/isa/mips/gen/vfputab.lisp
        ${XSPE_PPSSPP_VFPU_UTILS}
    DEPENDS vfpugen
    COMMENT "Regenerating src/isa/mips/gen/vfputab.lisp from PPSSPP ${XSPE_PPSSPP_VFPU_VERSION}"
    VERBATIM)
