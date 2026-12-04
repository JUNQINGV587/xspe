# SPDX-License-Identifier: GPL-3.0-or-later
# sys_skeletons: each skeleton machine's machine.cmake (docs/machines.md) stops a build and points
# at its README. A machine whose machine.cmake does not say "a skeleton" is not checked here.
add_test(NAME sys_skeletons
    COMMAND ${CMAKE_COMMAND} -DSYS=${PROJECT_SOURCE_DIR}/src/sys -P ${CMAKE_CURRENT_LIST_DIR}/skeleton-check.cmake)
