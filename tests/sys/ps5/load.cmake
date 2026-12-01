# SPDX-License-Identifier: GPL-3.0-or-later
# The PS5's loader on an executable of our own: mkps5.c (built with CC)
# writes OUT/eboot.elf, OUT/eboot.bin (the same in a SELF with the PS5's
# magic) and OUT/eboot4.bin (with the PS4's, which the PS5 loads too); the
# emulator binary loads each, headless and deterministic, and must say
# where the entry point is and how the one import was bound.
# cmake -DCC=... -DKIT=... -DSRC=<tests/sys/ps5> -DOUT=... -P load.cmake
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${CC} -std=c99 -O1 -o ${OUT}/mkps5 ${SRC}/mkps5.c RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${SRC}/mkps5.c does not build")
endif()
execute_process(COMMAND ${OUT}/mkps5 ${OUT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "mkps5 failed")
endif()
foreach(f eboot.elf eboot.bin eboot4.bin)
    execute_process(COMMAND ${KIT} --no-gpu --deterministic ${OUT}/${f}
        OUTPUT_FILE ${OUT}/${f}.log ERROR_FILE ${OUT}/${f}.err RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "the binary exited with ${rc} on ${f}: ${OUT}/${f}.log")
    endif()
    file(READ ${OUT}/${f}.log log)
    foreach(want "ps5: entry 00400000 of 1 modules; imports: 0 from modules, 0 HLE, 1 unknown"
                 "ps5: stopped at the entry point")
        string(FIND "${log}" "${want}" at)
        if(at LESS 0)
            message(FATAL_ERROR "${f}: no \"${want}\" in ${OUT}/${f}.log")
        endif()
    endforeach()
endforeach()
