# SPDX-License-Identifier: GPL-3.0-or-later
# gcngen: AMD's GCN ISA guide (pdftotext -layout of the PDF) -> src/isa/gcn/gen/*.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the PDF and pdftotext.
add_executable(gcngen gcngen.c sem.c)
target_compile_options(gcngen PRIVATE -Wall -Wextra)
set(XSPE_GCN_TEXT ${CMAKE_CURRENT_BINARY_DIR}/isa.txt CACHE INTERNAL "pdftotext of the GCN guide")
add_custom_command(OUTPUT ${XSPE_GCN_TEXT}
    COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_GCN_PDF} ${XSPE_GCN_TEXT}
    DEPENDS ${XSPE_GCN_PDF}
    COMMENT "pdftotext of AMD's GCN ISA guide")
add_custom_target(gcn_text DEPENDS ${XSPE_GCN_TEXT})
# rewrite the committed files (then review and commit them)
add_custom_target(gcn-regen
    COMMAND gcngen --text ${XSPE_GCN_TEXT} --sha256 ${XSPE_GCN_SHA256} --family gfx7 -o ${PROJECT_SOURCE_DIR}/src/isa/gcn/gen
    DEPENDS gcngen ${XSPE_GCN_TEXT}
    COMMENT "Regenerating src/isa/gcn/gen from AMD's GCN ISA guide")
