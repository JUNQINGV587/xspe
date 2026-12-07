# SPDX-License-Identifier: GPL-3.0-or-later
# A project of one test, configured by tests/cmake/enable_testing.cmake: cmake/testing.cmake's switch alone.
cmake_minimum_required(VERSION 3.25)
project(xspe_enable_testing NONE)
# OLD=ON stands for a tree configured before the option existed: it leaves the switch out
if(NOT OLD)
    include(${ROOT}/cmake/testing.cmake)
    xspe_testing_setup()
    if(XSPE_ENABLE_TESTING)
        add_test(NAME one COMMAND ${CMAKE_COMMAND} -E true)
    endif()
endif()
