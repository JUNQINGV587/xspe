# SPDX-License-Identifier: GPL-3.0-or-later
# RDNA (src/isa/rdna): the decoder on the RDNA 2 table (the gfx1030 model's) and on RDNA 1's with the BVH
# instructions (gfx1013's), whatever XSPE_RDNA_MODEL the build loads, against itself and against llvm-mc's words;
# the committed gen/ against a fresh gcngen run, and every instruction of each model against llvm-mc's
# disassembler for that gfx (REGEN mode only).
set(rdna_t ${CMAKE_CURRENT_LIST_DIR})
set(rdna_src ${PROJECT_SOURCE_DIR}/src/isa/rdna)
set(XSPE_RDNA_GFX1030 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1030.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna2.lisp ${rdna_src}/decode.lisp)
set(XSPE_RDNA_GFX1013 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1013.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna1.lisp ${rdna_src}/add/bvh.lisp
    ${rdna_src}/decode.lisp)
xspe_eval_test(rdna_decode ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/decode.lisp)
xspe_eval_test(rdna_decode_gfx1013 ${XSPE_CORE} ${XSPE_RDNA_GFX1013} ${rdna_t}/decode.lisp)
# the decoder lowered to C, with the build's machine's RDNA model replaced by gfx1030
xspe_lower_test(rdna ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/lower.lisp)
if(XSPE_REGEN AND TARGET gcngen AND XSPE_RDNA1_TEXT AND XSPE_RDNA2_TEXT)
    add_test(NAME rdna_regen
        COMMAND ${CMAKE_COMMAND} -DGCNGEN=$<TARGET_FILE:gcngen> -DTEXT1=${XSPE_RDNA1_TEXT} -DSHA1=${XSPE_RDNA1_SHA256}
            -DTEXT2=${XSPE_RDNA2_TEXT} -DSHA2=${XSPE_RDNA2_SHA256}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_regen -DREF=${rdna_src}/gen -P ${rdna_t}/regen.cmake)
endif()
find_program(XSPE_LLVM_MC NAMES llvm-mc llvm-mc19)
if(XSPE_REGEN AND XSPE_LLVM_MC)
    foreach(m gfx1030 gfx1013)
        string(TOUPPER ${m} M)
        add_test(NAME rdna_llvm_${m}
            COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DLLVM_MC=${XSPE_LLVM_MC} -DMCPU=${m}
                "-DINPUT=${XSPE_CORE};${XSPE_RDNA_${M}};${rdna_t}/llvm.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_llvm_${m}
                -P ${rdna_t}/llvm.cmake)
        set_tests_properties(rdna_llvm_${m} PROPERTIES TIMEOUT 900)
    endforeach()
endif()
