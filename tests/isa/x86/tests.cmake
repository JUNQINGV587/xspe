# SPDX-License-Identifier: GPL-3.0-or-later
# x86-64: semantics on sample values and the emitter's bytes, through ctil and ECL.
set(x86_t ${CMAKE_CURRENT_LIST_DIR})
lps3_ecl_test(x86_sem ${LPS3_CORE} ${LPS3_X86} ${x86_t}/sem.lisp)
lps3_ecl_test(x86_vec ${LPS3_CORE} ${LPS3_X86} ${x86_t}/vec.lisp)
lps3_ecl_test(x86_enc ${LPS3_CORE} ${LPS3_X86} ${x86_t}/enc.lisp)
lps3_ecl_test(x86_semall ${LPS3_CORE} ${LPS3_X86} ${x86_t}/semall.lisp)

# the emitter and decoder lowered to C (as the recompiler uses them), against ECL
if(LPS3_ECL)
    add_test(NAME lower_x86
        COMMAND ${CMAKE_COMMAND} -DCTIL=$<TARGET_FILE:ctil> -DPREFIX=${LPS3_PREFIX} -DECL=${LPS3_ECL} -DCC=${CMAKE_C_COMPILER}
            -DRT=${PROJECT_SOURCE_DIR}/tools/ctil/resolute -DOUT=${CMAKE_CURRENT_BINARY_DIR}/lower -DNAME=x86
            "-DINPUT=${LPS3_CORE};${LPS3_X86};${x86_t}/lower.lisp" -P ${PROJECT_SOURCE_DIR}/tests/lowcmp.cmake)
endif()

# the generated Lisp against its generator (the SDM's PDF and pdftotext, -DLPS3_REGEN=ON)
if(LPS3_REGEN AND TARGET sdmgen)
    add_test(NAME x86_regen
        COMMAND ${CMAKE_COMMAND} -DSDMGEN=$<TARGET_FILE:sdmgen> -DPDFTOTEXT=${LPS3_PDFTOTEXT} -DPDF=${LPS3_SDM_PDF}
            -DSHA=${LPS3_SDM_SHA256} "-DOVERRIDES=${LPS3_SDM_OVERRIDES}" -DOUT=${CMAKE_CURRENT_BINARY_DIR}/x86_regen
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/x86/gen -P ${x86_t}/regen.cmake)
endif()

# the cost model the build selected (LPS3_COST_CPU), and every committed one
lps3_ecl_test(x86_cost ${LPS3_CORE} ${LPS3_X86} ${x86_t}/cost.lisp)
file(GLOB x86_cost_models ${PROJECT_SOURCE_DIR}/src/isa/x86/cost/*.lisp)
list(REMOVE_ITEM x86_cost_models ${PROJECT_SOURCE_DIR}/src/isa/x86/cost/xclass.lisp)
list(SORT x86_cost_models)
lps3_ecl_test(x86_costall ${LPS3_CORE} ${LPS3_X86} ${x86_cost_models} ${x86_t}/costall.lisp)

# the cost models against their generator (ucas's sources, -DLPS3_REGEN=ON -DLPS3_UCAS_DIR=...)
if(LPS3_REGEN AND TARGET costgen)
    add_test(NAME cost_regen
        COMMAND ${CMAKE_COMMAND} -DCOSTGEN=$<TARGET_FILE:costgen> "-DARGS=${LPS3_COSTGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/cost_regen -DX86=${PROJECT_SOURCE_DIR}/src/isa/x86/cost
            -DSPIRV=${PROJECT_SOURCE_DIR}/src/isa/spirv/cost -P ${x86_t}/costgen.cmake)
endif()
