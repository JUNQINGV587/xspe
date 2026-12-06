# SPDX-License-Identifier: GPL-3.0-or-later
# The Turing macro unit (src/isa/mme2): our own macros, each result worked out by hand (ctil --eval). With
# XSPE_REGEN and a Mesa checkout (XSPE_MESA_DIR), mme2_sim runs the same words through Mesa's simulator
# (simref.c) and mme2_regen checks gen/enc.lisp against a fresh run of tools/mme2gen.
set(mme2_t ${CMAKE_CURRENT_LIST_DIR})
xspe_eval_test(mme2_sem ${XSPE_CORE} ${XSPE_LIB} ${XSPE_MME2} ${mme2_t}/asm.lisp ${mme2_t}/sem.lisp)
# three of mme2_sem's macros and a macro that never ends, cut off, lowered to C (too many steps for --eval)
xspe_lower_test(mme2 ${XSPE_CORE} ${XSPE_LIB} ${XSPE_MME2} ${mme2_t}/prog.lisp)
# (XSPE_REGEN, with a Mesa checkout at the commit gen/enc.lisp names: XSPE_MESA_DIR, tools/mme2gen/CMakeLists.txt)
set(XSPE_MESA_DIR "" CACHE PATH "a Mesa checkout, for the tests and generators that read Mesa (docs/refs.md)")
if(XSPE_REGEN AND XSPE_MESA_DIR AND TARGET mme2gen)
    # gen/enc.lisp against a fresh run of tools/mme2gen
    add_test(NAME mme2_regen
        COMMAND ${CMAKE_COMMAND} "-DCMD=$<TARGET_FILE:mme2gen>;-o;@OUT@;${XSPE_MME2GEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mme2gen/enc.lisp
            -DREF=${PROJECT_SOURCE_DIR}/src/isa/mme2/gen/enc.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/regenfile.cmake)
    # mme2_sem's macros on Mesa's simulator (simref.c, with open-gpu-doc's clc597.h for Mesa's headers)
    add_test(NAME mme2_sim
        COMMAND ${CMAKE_COMMAND} ${XSPE_CC_ARG} -DSRC=${mme2_t}/simref.c -DMESA=${XSPE_MESA_DIR}
            -DOGD=${XSPE_OPEN_GPU_DOC_DIR} -DOUT=${CMAKE_CURRENT_BINARY_DIR}/mme2-sim
            -DGOLDEN=${XSPE_GOLDEN_DIR}/mme2_sem.out -P ${mme2_t}/simref.cmake)
    set_tests_properties(mme2_sim PROPERTIES PASS_REGULAR_EXPRESSION "PASS")
endif()
