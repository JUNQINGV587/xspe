# SPDX-License-Identifier: GPL-3.0-or-later
# Lower and run fmalias.lisp and aliasedge.lisp with CTIL_FORCE_SOFT_ALIAS=1 so
# the 4 KiB software page-table path is exercised even on 4 KiB hosts.
set(soft_cc ${CC} -DCTIL_FORCE_SOFT_ALIAS=1)

function(run_soft name input expected)
    execute_process(COMMAND ${CMAKE_COMMAND}
            -DCTIL=${CTIL} -DPREFIX=${PREFIX} "-DCC=${soft_cc}"
            -DRT=${RT} -DOUT=${OUT}
            "-DINPUT=${input}" -DNAME=${name}
            -DEXPECTED=${expected} -P ${LOWCMP}
        OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "${name} failed (${rc}): ${err}${out}")
    endif()
endfunction()

run_soft(soft_fmalias "${INPUT_FMALIAS}" "${GOLDEN}/lower_fmalias.out")
run_soft(soft_aliasedge "${INPUT_ALIASEDGE}" "${GOLDEN}/lower_aliasedge.out")
