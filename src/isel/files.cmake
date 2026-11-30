# SPDX-License-Identifier: GPL-3.0-or-later
# The generic matcher, then the front-end of each guest/host pair of the
# build that has one: <guest><host>.lisp (SPIR-V is spv), then the pair's
# other files (<guest><host>*.lisp, e.g. rsxspvt.lisp, the run-time
# translator). LPS3_ISEL_CORE is the generic part, LPS3_ISEL_<PAIR> each
# pair's files (LPS3_ISEL_SPUSPV, LPS3_ISEL_RSXSPV, LPS3_ISEL_PPCX86), for
# tests that load one pair.
set(LPS3_ISEL_CORE
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/match.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tile.lisp
    ${CMAKE_CURRENT_LIST_DIR}/symexec.lisp)
list(APPEND LPS3_LISP ${LPS3_ISEL_CORE})
foreach(guest ${LPS3_GUESTS})
    foreach(host ${LPS3_GPU_ISAS} ${LPS3_HOST})
        string(REPLACE "spirv" "spv" h ${host})
        file(GLOB pair RELATIVE ${CMAKE_CURRENT_LIST_DIR} ${CMAKE_CURRENT_LIST_DIR}/${guest}${h}*.lisp)
        list(SORT pair)
        if(pair)
            string(TOUPPER ${guest}${h} name)
            set(LPS3_ISEL_${name})
            foreach(f ${pair})
                list(APPEND LPS3_ISEL_${name} ${CMAKE_CURRENT_LIST_DIR}/${f})
            endforeach()
            list(APPEND LPS3_LISP ${LPS3_ISEL_${name}})
        endif()
    endforeach()
endforeach()
