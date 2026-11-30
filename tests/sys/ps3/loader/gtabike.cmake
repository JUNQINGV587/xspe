# SPDX-License-Identifier: GPL-3.0-or-later
# GTA San Andreas played to the prologue's bike ride: the emulator binary in
# the control mode, the pad script gtabike.pad (boot, menu, New Game, the
# cutscene skipped, the BMX mounted, R2 held), deterministic. The run must
# reach frame FRAMES with no unknown or unimplemented calls, and the shown
# frame (OUT/kit-shot.ppm, 1280x720) must not be black where the street is.
# cmake -DKIT=... -DDISC=... -DPAD=... -DOUT=dir -DFRAMES=n -P gtabike.cmake
if(NOT EXISTS "${DISC}")
    message("SKIP: no disc image ${DISC}")
    return()
endif()
file(MAKE_DIRECTORY ${OUT})
file(REMOVE ${OUT}/kit-shot.ppm)
file(WRITE ${OUT}/commands "run ${FRAMES}\nshot\nstatus\nquit\n")
execute_process(COMMAND ${KIT} --headless --deterministic --control --pad-script ${PAD} --log 1 ${DISC}
    INPUT_FILE ${OUT}/commands WORKING_DIRECTORY ${OUT}
    OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
message("${out}${err}")
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "kit failed (${rc})")
endif()
if(NOT out MATCHES "ok frame ${FRAMES}\n")
    message(FATAL_ERROR "the run did not reach frame ${FRAMES}")
endif()
if(NOT out MATCHES "run: todo calls 0, unknown calls 0")
    message(FATAL_ERROR "unimplemented or unknown calls")
endif()
if(NOT EXISTS ${OUT}/kit-shot.ppm)
    message(FATAL_ERROR "no shot")
endif()
# the PPM header is "P6\n1280 720\n255\n" (15 bytes); a pixel of the street
# below the horizon, at (640, 500), must not be black
file(READ ${OUT}/kit-shot.ppm px OFFSET 1921935 LIMIT 3 HEX)
if(px STREQUAL "000000")
    message(FATAL_ERROR "the street is black")
endif()
message("pixel (640, 500): ${px}")
