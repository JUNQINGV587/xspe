# SPDX-License-Identifier: GPL-3.0-or-later
# Golden-output tests: run lpc, compare stdout with a .out file.
# Regenerate a golden file with: cmake -DACCEPT=1 -P tests/golden.cmake ...
function(lpc_golden name mode input expected)
    add_test(NAME ${name}
        COMMAND ${CMAKE_COMMAND}
            -DLPC=$<TARGET_FILE:lpc> -DMODE=${mode} -DINPUT=${input} -DEXPECTED=${expected}
            -P ${CMAKE_CURRENT_SOURCE_DIR}/golden.cmake)
endfunction()

lpc_golden(reader_basic --read ${CMAKE_CURRENT_SOURCE_DIR}/reader/basic.lisp
    ${CMAKE_CURRENT_SOURCE_DIR}/reader/basic.out)

# Evaluator tests: golden output, plus the same file run through ECL when it
# is installed (ECL is the reference Common Lisp; lpc must agree with it).
find_program(LPS3_ECL ecl)
set(LPS3_LISPDIR ${PROJECT_SOURCE_DIR}/lisp)
foreach(t basic)
    lpc_golden(eval_${t} "--eval -L ${LPS3_LISPDIR}" ${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.lisp
        ${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.out)
    if(LPS3_ECL)
        add_test(NAME eval_${t}_vs_ecl
            COMMAND ${CMAKE_COMMAND} -DLPC=$<TARGET_FILE:lpc> -DECL=${LPS3_ECL}
                -DLISPDIR=${LPS3_LISPDIR} -DINPUT=${CMAKE_CURRENT_SOURCE_DIR}/eval/${t}.lisp
                -P ${CMAKE_CURRENT_SOURCE_DIR}/ecl_compare.cmake)
    endif()
endforeach()
