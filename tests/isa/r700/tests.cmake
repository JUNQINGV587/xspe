# SPDX-License-Identifier: GPL-3.0-or-later
# The R700's encodings (src/isa/r700/gen): the committed file against a fresh r7gen run (REGEN mode only).
set(r700_t ${CMAKE_CURRENT_LIST_DIR})
if(XSPE_REGEN AND TARGET r7gen)
    add_test(NAME r700_regen
        COMMAND ${CMAKE_COMMAND} -DR7GEN=$<TARGET_FILE:r7gen> -DPDFTOTEXT=${XSPE_PDFTOTEXT} -DPDF=${XSPE_R700_PDF}
            -DSHA=${XSPE_R700_SHA256} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/r700_regen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/r700/gen/enc.lisp -P ${r700_t}/regen.cmake)
endif()
