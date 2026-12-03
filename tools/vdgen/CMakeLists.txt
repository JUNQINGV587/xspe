# SPDX-License-Identifier: GPL-3.0-or-later
# vdgen: 3dfx's SST-1 and Voodoo2 specifications (pdftotext -layout of the PDFs)
# -> src/isa/voodoo/gen/{sst1,voodoo2}.lisp. Built only with -DXSPE_REGEN=ON,
# where cmake/deps.cmake provides the PDFs and pdftotext.
add_executable(vdgen vdgen.c)
target_compile_options(vdgen PRIVATE -Wall -Wextra)
set(XSPE_VD_SST1_TEXT ${CMAKE_CURRENT_BINARY_DIR}/sst1.txt CACHE INTERNAL "pdftotext of the SST-1 specification")
set(XSPE_VD_V2_TEXT ${CMAKE_CURRENT_BINARY_DIR}/v2.txt CACHE INTERNAL "pdftotext of the Voodoo2 specification")
add_custom_command(OUTPUT ${XSPE_VD_SST1_TEXT}
    COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_VD_SST1_PDF} ${XSPE_VD_SST1_TEXT}
    DEPENDS ${XSPE_VD_SST1_PDF}
    COMMENT "pdftotext of 3dfx's SST-1 specification")
add_custom_command(OUTPUT ${XSPE_VD_V2_TEXT}
    COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_VD_V2_PDF} ${XSPE_VD_V2_TEXT}
    DEPENDS ${XSPE_VD_V2_PDF}
    COMMENT "pdftotext of 3dfx's Voodoo2 specification")
add_custom_target(vd_text DEPENDS ${XSPE_VD_SST1_TEXT} ${XSPE_VD_V2_TEXT})
# rewrite the committed files (then review and commit them)
add_custom_target(vd-regen
    COMMAND vdgen --text ${XSPE_VD_SST1_TEXT} --sha256 ${XSPE_VD_SST1_SHA256} --model sst1 -o ${PROJECT_SOURCE_DIR}/src/isa/voodoo/gen
    COMMAND vdgen --text ${XSPE_VD_V2_TEXT} --sha256 ${XSPE_VD_V2_SHA256} --model voodoo2 -o ${PROJECT_SOURCE_DIR}/src/isa/voodoo/gen
    DEPENDS vdgen ${XSPE_VD_SST1_TEXT} ${XSPE_VD_V2_TEXT}
    COMMENT "Regenerating src/isa/voodoo/gen from 3dfx's specifications")
