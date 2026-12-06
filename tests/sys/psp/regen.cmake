# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/sys/psp/gen/sce.lisp into the build tree and require an identical file.
# cmake -DPSPGEN=... -DVERSION=... -DIN=... -DOUT=... -DREF=... -P regen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${PSPGEN} -v ${VERSION} -o ${OUT}/sce.lisp ${IN} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "pspgen failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/sce.lisp ${REF} RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "src/sys/psp/gen/sce.lisp is stale: diff ${OUT}/sce.lisp ${REF}")
endif()
