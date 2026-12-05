# SPDX-License-Identifier: GPL-3.0-or-later
# gcngen: AMD's GCN ISA guide (pdftotext -layout of the PDF) -> src/isa/gcn/gen/*.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the PDF and pdftotext.
add_executable(gcngen gcngen.c sem.c gfx10.c)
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
# gfx10: AMD's RDNA 2 guide -> src/isa/rdna/gen/rdna2.lisp (gfx10.c)
set(XSPE_RDNA2_TEXT ${CMAKE_CURRENT_BINARY_DIR}/rdna2.txt CACHE INTERNAL "pdftotext of the RDNA 2 guide")
add_custom_command(OUTPUT ${XSPE_RDNA2_TEXT}
    COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_RDNA2_PDF} ${XSPE_RDNA2_TEXT}
    DEPENDS ${XSPE_RDNA2_PDF}
    COMMENT "pdftotext of AMD's RDNA 2 ISA guide")
add_custom_target(rdna2_text ALL DEPENDS ${XSPE_RDNA2_TEXT})
add_custom_target(rdna-regen
    COMMAND gcngen --text ${XSPE_RDNA2_TEXT} --sha256 ${XSPE_RDNA2_SHA256} --family gfx10 --model rdna2
        -o ${PROJECT_SOURCE_DIR}/src/isa/rdna/gen
    DEPENDS gcngen ${XSPE_RDNA2_TEXT}
    COMMENT "Regenerating src/isa/rdna/gen from AMD's RDNA 2 ISA guide")
