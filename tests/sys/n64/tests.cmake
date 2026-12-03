# SPDX-License-Identifier: GPL-3.0-or-later
# The N64 machine (src/sys/n64), in a build of it (XSPE_MACHINE=n64: its
# CPU accesses go through its memory map, src/isa/mips/bus.lisp): the
# hardware on hand-made cases (n64_dev; in an lle build n64_dev_lle, whose
# LLE-only cases differ), and the machine as a program, evaluated and
# lowered (n64_low, lower_n64_low). Until the processors are on the branch
# (machine.cmake's XSPE_N64_STUB), stub.lisp stands in for their contract
# (src/sys/n64/files.cmake puts it in XSPE_N64).
if(XSPE_MACHINE STREQUAL "n64")
    set(n64_t ${CMAKE_CURRENT_LIST_DIR})
    set(n64_machine ${XSPE_N64})
    if(XSPE_N64_STUB)
        set(n64_guests ${XSPE_MIPS})
    else()
        set(n64_guests ${XSPE_MIPS} ${XSPE_RDP})
    endif()
    set(n64_lisp ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${n64_guests} ${n64_machine})
    if(XSPE_MODE STREQUAL "lle")
        xspe_eval_test(n64_dev_lle ${n64_lisp} ${n64_t}/dev.lisp)
    else()
        xspe_eval_test(n64_dev ${n64_lisp} ${n64_t}/dev.lisp)
    endif()
    xspe_eval_test(n64_low ${n64_lisp} ${n64_t}/low.lisp ${n64_t}/run.lisp)
    xspe_lower_test(n64_low ${n64_lisp} ${n64_t}/low.lisp)
endif()

# a cartridge the user has (never in git): the binary boots it and runs
set(XSPE_TEST_N64_ROM "" CACHE FILEPATH "an N64 ROM image for the test n64_rom (skipped when empty)")
if(XSPE_MACHINE STREQUAL "n64" AND TARGET ${XSPE_PREFIX})
    add_test(NAME n64_rom
        COMMAND ${CMAKE_COMMAND} -DKIT=$<TARGET_FILE:${XSPE_PREFIX}> "-DROM=${XSPE_TEST_N64_ROM}" -DFRAMES=60
            -P ${CMAKE_CURRENT_LIST_DIR}/rom.cmake)
    set_tests_properties(n64_rom PROPERTIES SKIP_REGULAR_EXPRESSION "SKIP: " TIMEOUT 600 LABELS rom)
endif()
