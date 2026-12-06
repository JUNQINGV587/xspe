# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerate src/isa/mips/gen/vfputab.lisp into the build tree and require an identical file.
# cmake -DVFPUGEN=... -DVERSION=... -DIN=... -DOUT=... -DREF=... -P vfpuregen.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT})
execute_process(COMMAND ${VFPUGEN} -v ${VERSION} -o ${OUT}/vfputab.lisp ${IN} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "vfpugen failed (${rc})")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/vfputab.lisp ${REF} RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "src/isa/mips/gen/vfputab.lisp is stale: diff ${OUT}/vfputab.lisp ${REF}")
endif()
