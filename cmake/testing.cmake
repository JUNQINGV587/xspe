# SPDX-License-Identifier: GPL-3.0-or-later
# XSPE_ENABLE_TESTING: the tests (tests/ and ctil's own) are configured only when it is ON. A new tree takes OFF, so a
# user's build makes no test target and registers no test (Liz, 07/12); a developer's tree passes ON. A tree configured
# before the option existed keeps its tests: it takes ON, and says so, so a reconfigure does not drop them.
macro(xspe_testing_setup)
    if(NOT DEFINED CACHE{XSPE_ENABLE_TESTING})
        if(EXISTS "${CMAKE_BINARY_DIR}/CMakeCache.txt")
            set(XSPE_ENABLE_TESTING ON CACHE BOOL "configure the tests (tests/ and ctil's own): OFF in a new tree")
            message(STATUS "XSPE_ENABLE_TESTING: this tree was configured before the option existed, so it keeps its "
                           "tests (ON); a new tree takes OFF")
        else()
            set(XSPE_ENABLE_TESTING OFF CACHE BOOL "configure the tests (tests/ and ctil's own): OFF in a new tree")
        endif()
    endif()
    if(XSPE_ENABLE_TESTING)
        enable_testing()
    else()
        message(STATUS "XSPE_ENABLE_TESTING is OFF: no test is configured (-DXSPE_ENABLE_TESTING=ON configures them)")
    endif()
endmacro()
