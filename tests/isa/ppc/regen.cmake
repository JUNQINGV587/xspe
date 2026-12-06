# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/ppc/gen/ps.lisp into the build tree and require an identical file.
# cmake -DPPCGEN=... -DARGS=... -DOUT=... -DREF=... -P regen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${PPCGEN} ${ARGS} -o ${OUT}/ps.lisp RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ppcgen failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/ps.lisp ${REF} RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "src/isa/ppc/gen/ps.lisp is stale: diff ${OUT}/ps.lisp ${REF}")
endif()
