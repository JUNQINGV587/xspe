# SPDX-License-Identifier: GPL-3.0-or-later
# The generic matcher, then the front-end of each guest/host pair of the
# build that has one: <guest><host>.lisp (SPIR-V is spv).
list(APPEND LPS3_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/match.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tile.lisp
    ${CMAKE_CURRENT_LIST_DIR}/symexec.lisp)
foreach(guest ${LPS3_GUESTS})
    foreach(host ${LPS3_GPU_ISAS} ${LPS3_HOST})
        string(REPLACE "spirv" "spv" h ${host})
        if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${guest}${h}.lisp)
            list(APPEND LPS3_LISP ${CMAKE_CURRENT_LIST_DIR}/${guest}${h}.lisp)
        endif()
    endforeach()
endforeach()
