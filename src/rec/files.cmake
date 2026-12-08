# SPDX-License-Identifier: GPL-3.0-or-later
# The recompiler for the CPU host: the guest-neutral core, with the pair
# glue of each guest the machine recompiles (XSPE_MACHINE_REC_PAIRS,
# cmake/switch.cmake: <guest><host>m.lisp, its register map, before the
# emitter; <guest><host>.lisp, its emitters and run loops, last, after
# <guest>.lisp when the guest has glue its hosts share: mips.lisp, the
# MIPS models' glue, so no mips<host>.lisp follows it), then the machine's
# part of it when the machine has one (<machine>.lisp: the N64's, the
# PS1's: where code and memory are in its map, the step entry, its run loop),
# and a guest of the machine's own that only this host recompiles
# (<machine><host>m.lisp, its map, with the others; <machine><host>.lisp,
# its glue, last: the N64's RSP on x86-64).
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
    # the machine's own guest on this host alone (the N64's RSP on x86-64): its map, before the emitter
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}${XSPE_HOST}m.lisp)
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}${XSPE_HOST}m.lisp)
    endif()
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
    # --explore's share (explore.lisp), before the glue whose DEFINE-REC-GUEST expands it: a build with the
    # explore switch (cmake/switch.cmake)
    if(XSPE_WITH_EXPLORE)
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/explore.lisp)
    endif()
    foreach(p ${xspe_rec_pairs})
        string(REGEX REPLACE "${XSPE_HOST}$" "" guest ${p})
        if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${guest}.lisp)
            list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${guest}.lisp)
        endif()
        if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${p}.lisp)
            list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${p}.lisp)
        endif()
    endforeach()
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}.lisp)
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}.lisp)
    endif()
    # and its glue, last
    if(EXISTS ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}${XSPE_HOST}.lisp)
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/${XSPE_MACHINE}${XSPE_HOST}.lisp)
    endif()
endif()
