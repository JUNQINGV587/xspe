# SPDX-License-Identifier: GPL-3.0-or-later
# Build tests/isa/spirv/module.lisp's module with ctil and with ECL, require the
# same bytes, then validate it with spirv-val (when found).
# cmake -DCTIL=... -DECL=... -DVAL=... -DINPUT="files" -DOUT=dir -P modval.cmake
file(MAKE_DIRECTORY ${OUT})
file(WRITE ${OUT}/out-ctil.lisp "(defvar lps3.spirv::*spv-out* \"${OUT}/module-ctil.spv\")\n")
file(WRITE ${OUT}/out-ecl.lisp "(defvar lps3.spirv::*spv-out* \"${OUT}/module-ecl.spv\")\n")
file(REMOVE ${OUT}/module-ctil.spv ${OUT}/module-ecl.spv)
list(POP_BACK INPUT test)
execute_process(COMMAND ${CTIL} --eval ${INPUT} ${OUT}/out-ctil.lisp ${test}
    OUTPUT_QUIET ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil failed (${rc}): ${err}")
endif()
set(loads)
foreach(f ${INPUT} ${OUT}/out-ecl.lisp ${test})
    list(APPEND loads --load ${f})
endforeach()
execute_process(COMMAND ${ECL} --norc -q
        --eval "(setq *debugger-hook* (lambda (c h) (declare (ignore h)) (format *error-output* \"~A~%\" c) (ext:quit 1)))"
        ${loads} --eval "(ext:quit 0)"
    OUTPUT_QUIET ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ecl failed (${rc}): ${err}")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -E compare_files ${OUT}/module-ctil.spv ${OUT}/module-ecl.spv
    RESULT_VARIABLE d)
if(NOT d EQUAL 0)
    message(FATAL_ERROR "ctil and ECL wrote different modules (${OUT})")
endif()
if(VAL)
    execute_process(COMMAND ${VAL} --target-env vulkan1.1 ${OUT}/module-ecl.spv
        ERROR_VARIABLE err OUTPUT_VARIABLE out RESULT_VARIABLE rc)
    if(NOT rc EQUAL 0)
        message(FATAL_ERROR "spirv-val rejects the module: ${out}${err}")
    endif()
else()
    message(STATUS "spirv-val not found: module not validated")
endif()
