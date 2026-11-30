# SPDX-License-Identifier: GPL-3.0-or-later
# The recompiler for the CPU host (x86-64): the guest-neutral core, with
# the pair glue of the build's guest (<guest>x86m.lisp, its register map,
# before the emitter; <guest>x86.lisp, its emitters and run loops, last).
set(lps3_rec_pairs)
foreach(guest ${LPS3_GUESTS})
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${guest}${LPS3_HOST}.lisp)
        list(APPEND lps3_rec_pairs ${guest}${LPS3_HOST})
    endif()
endforeach()
if(lps3_rec_pairs)
    list(APPEND LPS3_LISP
        ${CMAKE_CURRENT_LIST_DIR}/package.lisp
        ${CMAKE_CURRENT_LIST_DIR}/regmap.lisp)
    foreach(p ${lps3_rec_pairs})
        list(APPEND LPS3_LISP ${CMAKE_CURRENT_LIST_DIR}/${p}m.lisp)
    endforeach()
    list(APPEND LPS3_LISP
        ${CMAKE_CURRENT_LIST_DIR}/hosts.lisp
        ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen.lisp
        ${CMAKE_CURRENT_LIST_DIR}/block.lisp)
    foreach(p ${lps3_rec_pairs})
        list(APPEND LPS3_LISP ${CMAKE_CURRENT_LIST_DIR}/${p}.lisp)
    endforeach()
endif()
