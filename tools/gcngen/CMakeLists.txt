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
# gfx10: AMD's RDNA 1 and RDNA 2 guides -> src/isa/rdna/gen/rdna1.lisp, rdna2.lisp (gfx10.c), and RDNA 2's
# semantics, sem-rdna2.lisp and unread-rdna2.lisp (gfx10.c, sem.c)
set(xspe_rdna_regen)
foreach(n 1 2)
    set(XSPE_RDNA${n}_TEXT ${CMAKE_CURRENT_BINARY_DIR}/rdna${n}.txt CACHE INTERNAL "pdftotext of the RDNA ${n} guide")
    add_custom_command(OUTPUT ${XSPE_RDNA${n}_TEXT}
        COMMAND ${XSPE_PDFTOTEXT} -layout ${XSPE_RDNA${n}_PDF} ${XSPE_RDNA${n}_TEXT}
        DEPENDS ${XSPE_RDNA${n}_PDF}
        COMMENT "pdftotext of AMD's RDNA ${n} ISA guide")
    add_custom_target(rdna${n}_text ALL DEPENDS ${XSPE_RDNA${n}_TEXT})
    # RDNA 2's semantics too (--sem: chapter 12's pseudo-code -> gen/sem-rdna2.lisp, gen/unread-rdna2.lisp)
    set(xspe_rdna_sem)
    if(n EQUAL 2)
        set(xspe_rdna_sem --sem)
    endif()
    list(APPEND xspe_rdna_regen
        COMMAND gcngen --text ${XSPE_RDNA${n}_TEXT} --sha256 ${XSPE_RDNA${n}_SHA256} --family gfx10 --model rdna${n}
            ${xspe_rdna_sem} -o ${PROJECT_SOURCE_DIR}/src/isa/rdna/gen)
endforeach()
add_custom_target(rdna-regen ${xspe_rdna_regen}
    DEPENDS gcngen ${XSPE_RDNA1_TEXT} ${XSPE_RDNA2_TEXT}
    COMMENT "Regenerating src/isa/rdna/gen from AMD's RDNA 1 and RDNA 2 ISA guides")
