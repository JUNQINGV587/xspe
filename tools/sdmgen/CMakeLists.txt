# SPDX-License-Identifier: GPL-3.0-or-later
# sdmgen: the Intel SDM, Volume 2 (pdftotext -layout of the PDF) -> src/target/x86/gen/*.lisp.
# Built only with -DLPS3_REGEN=ON, where cmake/deps.cmake provides the PDF and pdftotext.
add_executable(sdmgen main.c util.c pages.c code.c forms.c lisp.c)
target_compile_options(sdmgen PRIVATE -Wall -Wextra)

file(GLOB LPS3_SDM_OVERRIDES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/sdm/*.sdm)
list(SORT LPS3_SDM_OVERRIDES)
set(LPS3_SDM_OVERRIDES ${LPS3_SDM_OVERRIDES} CACHE INTERNAL "the SDM's override pages")
set(LPS3_SDM_TEXT ${CMAKE_CURRENT_BINARY_DIR}/sdm.txt CACHE INTERNAL "pdftotext of the SDM")
add_custom_command(OUTPUT ${LPS3_SDM_TEXT}
    COMMAND ${LPS3_PDFTOTEXT} -layout ${LPS3_SDM_PDF} ${LPS3_SDM_TEXT}
    DEPENDS ${LPS3_SDM_PDF}
    COMMENT "pdftotext of the Intel SDM, Volume 2")
add_custom_target(sdm_text DEPENDS ${LPS3_SDM_TEXT})

# rewrite the committed files (then review and commit them); the cut pages go to sdm.pages here, for reading
add_custom_target(x86-regen
    COMMAND sdmgen --text ${LPS3_SDM_TEXT} --sha256 ${LPS3_SDM_SHA256} --pages ${CMAKE_CURRENT_BINARY_DIR}/sdm.pages
        -o ${PROJECT_SOURCE_DIR}/src/target/x86/gen ${LPS3_SDM_OVERRIDES}
    DEPENDS sdmgen ${LPS3_SDM_TEXT}
    COMMENT "Regenerating src/target/x86/gen from the Intel SDM")
