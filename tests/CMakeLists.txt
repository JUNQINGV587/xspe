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
