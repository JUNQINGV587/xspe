# SPDX-License-Identifier: GPL-3.0-or-later
# tools/xcc on what ctil's C for a kit (kit.c) asks of it: its size (the
# preprocessor and the parser stay linear in the file), and the GNU C it is
# written in, each piece against a golden file.
if(XSPE_BUILD_XCC AND TARGET xcc)
    # __LINE__ written, and out of a macro
    xspe_cc_test(xcc_line --tree line.c)
    add_test(NAME xcc_lines
        COMMAND ${CMAKE_COMMAND} -DXCC=$<TARGET_FILE:xcc> -DOUT=${CMAKE_CURRENT_BINARY_DIR} -DN=200000
            -DLIMIT=30 -P ${cc_t}/lines.cmake)
    set_tests_properties(xcc_lines PROPERTIES TIMEOUT 60)
endif()
