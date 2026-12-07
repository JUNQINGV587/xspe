# SPDX-License-Identifier: GPL-3.0-or-later
# The recompiler for the CPU host: the guest-neutral core, with the pair
# glue of each guest the machine recompiles (XSPE_MACHINE_REC_PAIRS,
# cmake/switch.cmake: <guest><host>m.lisp, its register map, before the
# emitter; <guest><host>.lisp, its emitters and run loops, last, after
# <guest>.lisp when the guest has glue its hosts share: mips.lisp).
# (none in a build whose guests run in their interpreters only, XSPE_MACHINE_INTERP)
set(xspe_rec_pairs)
if(NOT XSPE_MACHINE_INTERP)
    set(xspe_rec_pairs ${XSPE_MACHINE_REC_PAIRS})
endif()
if(xspe_rec_pairs)
    list(APPEND XSPE_LISP
        ${CMAKE_CURRENT_LIST_DIR}/package.lisp
        ${CMAKE_CURRENT_LIST_DIR}/regmap.lisp)
    foreach(p ${xspe_rec_pairs})
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${p}m.lisp)
    endforeach()
    list(APPEND XSPE_LISP
        ${CMAKE_CURRENT_LIST_DIR}/hosts.lisp
        ${CMAKE_CURRENT_LIST_DIR}/emit.lisp
        ${CMAKE_CURRENT_LIST_DIR}/vec.lisp
        ${CMAKE_CURRENT_LIST_DIR}/space.lisp
        ${CMAKE_CURRENT_LIST_DIR}/gen.lisp
        ${CMAKE_CURRENT_LIST_DIR}/block.lisp
        ${CMAKE_CURRENT_LIST_DIR}/lcode.lisp
        ${CMAKE_CURRENT_LIST_DIR}/guest.lisp
        ${CMAKE_CURRENT_LIST_DIR}/place.lisp)
    foreach(p ${xspe_rec_pairs})
        string(REGEX REPLACE "${XSPE_HOST}$" "" guest ${p})
        if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${guest}.lisp)
            list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${guest}.lisp)
        endif()
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${p}.lisp)
    endforeach()
endif()
