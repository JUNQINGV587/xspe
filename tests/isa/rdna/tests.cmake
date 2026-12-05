# SPDX-License-Identifier: GPL-3.0-or-later
# RDNA (src/isa/rdna): the decoder on the RDNA 2 table (the gfx1030 model's, whatever XSPE_RDNA_MODEL the build
# loads), against itself and against llvm-mc's words; the committed gen/ against a fresh gcngen run, and every
# instruction against llvm-mc's disassembler (REGEN mode only).
set(rdna_t ${CMAKE_CURRENT_LIST_DIR})
set(rdna_src ${PROJECT_SOURCE_DIR}/src/isa/rdna)
set(XSPE_RDNA_GFX1030 ${rdna_src}/package.lisp ${rdna_src}/model/gfx1030.lisp ${rdna_src}/state.lisp
    ${rdna_src}/defrdna.lisp ${rdna_src}/formats.lisp ${rdna_src}/gen/rdna2.lisp ${rdna_src}/decode.lisp)
xspe_eval_test(rdna_decode ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/decode.lisp)
# the decoder lowered to C, with the build's machine's RDNA model replaced by gfx1030
xspe_lower_test(rdna ${XSPE_CORE} ${XSPE_RDNA_GFX1030} ${rdna_t}/lower.lisp)
if(XSPE_REGEN AND TARGET gcngen AND XSPE_RDNA2_TEXT)
    add_test(NAME rdna_regen
        COMMAND ${CMAKE_COMMAND} -DGCNGEN=$<TARGET_FILE:gcngen> -DTEXT=${XSPE_RDNA2_TEXT} -DSHA=${XSPE_RDNA2_SHA256}
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_regen -DREF=${rdna_src}/gen -P ${rdna_t}/regen.cmake)
endif()
find_program(XSPE_LLVM_MC NAMES llvm-mc llvm-mc19)
if(XSPE_REGEN AND XSPE_LLVM_MC)
    add_test(NAME rdna_llvm
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DLLVM_MC=${XSPE_LLVM_MC}
            "-DINPUT=${XSPE_CORE};${XSPE_RDNA_GFX1030};${rdna_t}/llvm.lisp" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/rdna_llvm
            -P ${rdna_t}/llvm.cmake)
    set_tests_properties(rdna_llvm PROPERTIES TIMEOUT 900)
endif()
