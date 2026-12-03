# SPDX-License-Identifier: GPL-3.0-or-later
# IA-32 (src/isa/i386): its models, the emitter's bytes, the generated forms. The tests pin their model
# and features (model/<m>.lisp, feat0.lisp or featsse.lisp in place of the build's choice), so their
# output does not depend on XSPE_I386_MODEL.
set(i386_t ${CMAKE_CURRENT_LIST_DIR})
set(i386_src ${PROJECT_SOURCE_DIR}/src/isa/i386)
# XSPE_I386 with model M and the feature file F
function(i386_files out m f)
    set(l ${XSPE_I386})
    list(TRANSFORM l REPLACE "/model/[a-z0-9]+\\.lisp$" "/model/${m}.lisp")
    list(TRANSFORM l REPLACE "^.*/i386feat\\.lisp$" "${f}")
    set(${out} ${l} PARENT_SCOPE)
endfunction()
foreach(m i486 i586 i686)
    i386_files(files_${m} ${m} ${i386_t}/feat0.lisp)
    xspe_eval_test(i386_model_${m} ${XSPE_CORE} ${files_${m}} ${i386_t}/model.lisp)
endforeach()
i386_files(files_p3 i686 ${i386_t}/featsse.lisp)
xspe_eval_test(i386_model_p3 ${XSPE_CORE} ${files_p3} ${i386_t}/model.lisp)
# the emitter against LLVM and the decoder against the emitter, every form of the i686 model
xspe_eval_test(i386_enc ${XSPE_CORE} ${files_i686} ${i386_t}/enc.lisp)
# code of the i486 that names a P6 form: refused
xspe_eval_test(i386_refuse ${XSPE_CORE} ${files_i486} ${i386_t}/refuse.lisp)

# the generated Lisp against its generator (the SDM's PDF and pdftotext, -DXSPE_REGEN=ON)
if(XSPE_REGEN AND TARGET sdmgen)
    add_test(NAME i386_regen
        COMMAND ${CMAKE_COMMAND} -DSDMGEN=$<TARGET_FILE:sdmgen> -DPDFTOTEXT=${XSPE_PDFTOTEXT} -DPDF=${XSPE_SDM_PDF}
            -DSHA=${XSPE_SDM_SHA256} "-DOVERRIDES=${XSPE_SDM_OVERRIDES};${XSPE_SDM32_OVERRIDES}" -DMODE=32
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/i386_regen -DREF=${PROJECT_SOURCE_DIR}/src/isa/i386/gen
            -P ${PROJECT_SOURCE_DIR}/tests/isa/x86/regen.cmake)
endif()

# the guest role's step (guest.lisp) on small programs: the i486 (CMOVcc raises #UD) and the i686
foreach(m i486 i686)
    xspe_eval_test(i386_step_${m} ${XSPE_CORE} ${files_${m}} ${i386_src}/guest.lisp ${i386_t}/step.lisp)
endforeach()
# the emitter, the decoder and the step lowered to C (the i686)
xspe_lower_test(i386 ${XSPE_CORE} ${files_i686} ${i386_src}/guest.lisp ${i386_t}/lower.lisp)
# the cost models of the host role (cost.lisp, cost/<model>.lisp)
xspe_eval_test(i386_cost ${XSPE_CORE} ${files_i686} ${i386_src}/cost/i486.lisp ${i386_src}/cost/p5.lisp
    ${i386_src}/cost/p6.lisp ${i386_src}/cost.lisp ${i386_t}/cost.lisp)
