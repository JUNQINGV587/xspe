# SPDX-License-Identifier: GPL-3.0-or-later
# xbox_krnl_regen: xkgen (XKGEN, with ARGS: --from and nxdk's .def) writes OUT; it must equal WANT, the
# committed src/sys/xbox/kernel/gen/exports.lisp.
execute_process(COMMAND ${XKGEN} --out ${OUT} ${ARGS} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "xkgen failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT} ${WANT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${OUT} differs from ${WANT}: run the target xbox_krnl_gen and commit the file")
endif()
