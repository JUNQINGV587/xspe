# SPDX-License-Identifier: GPL-3.0-or-later
# The control mode (control.lisp, with the unix and vulkan resolutes, no GPU used): an answer after the guest's
# console text left without a newline starts on a line of its own.
# cmake -DCTIL=... -DCC=... -DRT=<resolute dir> -DVKINC=... -DVKLIB=... -DINPUT="files" -DOUT=dir -P control.cmake
include(${CMAKE_CURRENT_LIST_DIR}/../prefix.cmake)
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${CTIL} --emit ${OUT}/control.c -R unix,vulkan ${ctil_prefix} ${INPUT}
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil --emit failed: ${err}")
endif()
set(flags -std=c99 -ffp-contract=off -O2 -Wall -Wextra -Werror -Wno-unused-variable -Wno-unused-label -Wno-unused-parameter
    -Wno-unused-function -Wno-unused-but-set-variable ${cc_prefix})
execute_process(COMMAND ${CC} ${flags} -I${RT}/common -I${RT}/unix -I${RT}/vulkan -I${VKINC}
        ${OUT}/control.c ${RT}/unix/unix.c ${RT}/unix/media.c ${RT}/vulkan/vulkan.c ${RT}/vulkan/present.c ${VKLIB} -lm -pthread -o ${OUT}/control
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the binary failed: ${err}")
endif()
set(failed "")
# run the binary with COMMANDS on stdin and LIVE as the hand -> its stdout and exit status in out and rc
function(control commands live)
    file(WRITE ${OUT}/commands.txt "${commands}")
    file(WRITE ${OUT}/live.pad "${live}")
    execute_process(COMMAND ${CMAKE_COMMAND} -E env KIT_PAD_LIVE=${OUT}/live.pad KIT_INPUT=none
            ${OUT}/control --no-gpu --deterministic --control image
        INPUT_FILE ${OUT}/commands.txt OUTPUT_VARIABLE o ERROR_VARIABLE e RESULT_VARIABLE r TIMEOUT 60)
    set(out "${o}" PARENT_SCOPE)
    set(rc "${r}" PARENT_SCOPE)
    message("commands \"${commands}\", hand \"${live}\": exit ${r}\n${o}${e}")
endfunction()
# the answer after "tty:" on a line of its own, and the next one too
control("run 5\nstatus\nquit\n" "")
if(NOT rc EQUAL 0 OR NOT out MATCHES "tty:\nok frame 5\nok\n")
    string(APPEND failed "\n  the answer after a partial line (exit ${rc}):\n${out}")
endif()
if(failed)
    message(FATAL_ERROR "the control mode:${failed}")
endif()
message("the control mode: its answers on lines of their own")
