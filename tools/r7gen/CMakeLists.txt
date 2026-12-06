# SPDX-License-Identifier: GPL-3.0-or-later
# r7gen: AMD's R700-Family ISA guide (pdftotext -layout of the PDF) -> src/isa/r700/gen/enc.lisp.
# Built only with -DXSPE_REGEN=ON, where cmake/deps.cmake provides the PDF and pdftotext.
add_executable(r7gen r7gen.c)
target_compile_options(r7gen PRIVATE -Wall -Wextra)
set(XSPE_R700_TEXT ${CMAKE_CURRENT_BINARY_DIR}/isa.txt CACHE INTERNAL "pdftotext of the R700 guide")
add_custom_command(OUTPUT ${XSPE_R700_TEXT}
    COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_R700_PDF} ${XSPE_R700_TEXT}
    DEPENDS ${XSPE_R700_PDF}
    COMMENT "pdftotext of AMD's R700 ISA guide")
# rewrite the committed file (then review and commit it)
add_custom_target(r700-regen
    COMMAND r7gen --text ${XSPE_R700_TEXT} --sha256 ${XSPE_R700_SHA256} -o ${PROJECT_SOURCE_DIR}/src/isa/r700/gen/enc.lisp
    DEPENDS r7gen ${XSPE_R700_TEXT}
    COMMENT "Regenerating src/isa/r700/gen from AMD's R700 ISA guide")
