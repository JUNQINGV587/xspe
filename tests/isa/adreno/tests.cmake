# SPDX-License-Identifier: GPL-3.0-or-later
# Adreno (src/isa/adreno): the tables on the a610 model (a6xx) and on the a830 (a8xx), whatever
# XSPE_ADRENO_MODEL the build loads; the committed gen/ against a fresh adrenogen run (REGEN mode).
set(adreno_t ${CMAKE_CURRENT_LIST_DIR})
set(adreno_src ${PROJECT_SOURCE_DIR}/src/isa/adreno)
foreach(m a610 a830)
    string(TOUPPER ${m} M)
    set(XSPE_ADRENO_${M} ${adreno_src}/package.lisp ${adreno_src}/model/${m}.lisp ${adreno_src}/defregs.lisp
        ${adreno_src}/gen/regs.lisp ${adreno_src}/defir3.lisp ${adreno_src}/gen/ir3.lisp)
    xspe_eval_test(adreno_tables_${m} ${XSPE_CORE} ${XSPE_ADRENO_${M}} ${adreno_t}/tables.lisp)
endforeach()
# what the lookups refuse, each with the value given and what the chip has (a610)
foreach(r field enum chip fit)
    xspe_eval_test(adreno_refuse_${r} ${XSPE_CORE} ${XSPE_ADRENO_A610} ${adreno_t}/refuse-${r}.lisp)
endforeach()
if(XSPE_REGEN AND TARGET adrenogen)
    add_test(NAME adreno_regen
        COMMAND ${CMAKE_COMMAND} -DADRENOGEN=$<TARGET_FILE:adrenogen> "-DARGS=${XSPE_ADRENOGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/adreno_regen -DREF=${adreno_src}/gen -P ${adreno_t}/regen.cmake)
endif()
