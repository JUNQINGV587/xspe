# SPDX-License-Identifier: GPL-3.0-or-later
# cmake/costauto.cmake refuses a src/isa/vk/gpus.lisp it cannot hold to: a form it does not read, a chip or a
# family used before it is defined, a model with no file; each refusal names the line or the value. And
# XSPE_COST_GPU takes a model's name only: a name from before the models went by chip is refused, named. Each table
# goes in a tree of its own under OUT, read by this script again in CHILD mode.
# cmake -DSRC=<source tree> -DOUT=<dir> -P costtable.cmake
cmake_minimum_required(VERSION 3.28)
if(CHILD STREQUAL "model")
    include(${SRC}/cmake/costauto.cmake)
    xspe_cost_gpu_known(${MODEL} ${SRC})
    message("${MODEL} is a model")
    return()
elseif(CHILD)
    include(${SRC}/cmake/costauto.cmake)
    xspe_cost_gpu_for(m why 4098 29663 "AMD Radeon RX 6700 XT (RADV NAVI22)" ${TREE})
    message("took ${m}: ${why}")
    return()
endif()
set(head "(defgpudriver \"RADV\")\n(defgpufamily \"RDNA2\" #x1002 nil)\n")
set(failed "")
# table body, what the refusal must say
set(tables
    "(defgpuchip \"NAVI22\" \"RDNA9\" nil)" "chip NAVI22's family RDNA9 is not defined before it"
    "(defgpudevice #x1002 #x73df \"NAVI99\" nil \"x\")" "device 1002:73df's chip NAVI99 is not defined before it"
    "(defgpuchip \"NAVI22\" \"RDNA2\" nosuchmodel)" "model nosuchmodel is not one of src/isa/spirv/cost (navi22)"
    "(defgpuname #x1002 :suffix \"AMD\" \"NAVI22\")" "a form cmake/costauto.cmake does not read: (defgpuname #x1002 :suffix"
    "(defgpuname #x1002 :exact \"AMD\" \"NAVI77\")" "the name \"AMD\"'s chip NAVI77 is not defined before it")
list(LENGTH tables n)
math(EXPR last "${n} / 2 - 1")
foreach(i RANGE ${last})
    math(EXPR a "${i} * 2")
    math(EXPR b "${i} * 2 + 1")
    list(GET tables ${a} body)
    list(GET tables ${b} want)
    set(tree ${OUT}/table${i})
    file(REMOVE_RECURSE ${tree})
    file(WRITE ${tree}/src/isa/vk/gpus.lisp "${head}${body}\n")
    file(WRITE ${tree}/src/isa/spirv/cost/amd/rdna2/navi22.lisp "")
    execute_process(COMMAND ${CMAKE_COMMAND} -DCHILD=1 -DSRC=${SRC} -DTREE=${tree} -P ${CMAKE_CURRENT_LIST_FILE}
        RESULT_VARIABLE rc OUTPUT_VARIABLE out ERROR_VARIABLE err)
    string(REPLACE "\n" " " flat "${err}")
    string(REGEX REPLACE " +" " " flat "${flat}")
    string(FIND "${flat}" "${want}" at)
    if(rc EQUAL 0 OR at LESS 0)
        string(APPEND failed "\n  ${body}: exit ${rc}, wanted a refusal that says [${want}]; it said [${flat}${out}]")
    else()
        message(STATUS "refused, as wanted: ${body}")
    endif()
endforeach()
# XSPE_COST_GPU names a model by its chip: a name from before (the GT 1030's) is refused, the models listed
execute_process(COMMAND ${CMAKE_COMMAND} -DCHILD=model -DMODEL=gt1030 -DSRC=${SRC} -P ${CMAKE_CURRENT_LIST_FILE}
    RESULT_VARIABLE rc OUTPUT_VARIABLE out ERROR_VARIABLE err)
string(REPLACE "\n" " " flat "${err}")
string(REGEX REPLACE " +" " " flat "${flat}")
if(rc EQUAL 0 OR NOT flat MATCHES "XSPE_COST_GPU=gt1030: no such model \\([^)]*gp108[^)]*\\)")
    string(APPEND failed "\n  XSPE_COST_GPU=gt1030: exit ${rc}, wanted a refusal naming it and listing gp108; it said [${flat}${out}]")
else()
    message(STATUS "refused, as wanted: XSPE_COST_GPU=gt1030")
endif()
execute_process(COMMAND ${CMAKE_COMMAND} -DCHILD=model -DMODEL=gp108 -DSRC=${SRC} -P ${CMAKE_CURRENT_LIST_FILE}
    RESULT_VARIABLE rc OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT rc EQUAL 0)
    string(APPEND failed "\n  XSPE_COST_GPU=gp108: exit ${rc}, wanted it taken; it said [${err}${out}]")
endif()
if(failed)
    message(FATAL_ERROR "src/isa/vk/gpus.lisp and XSPE_COST_GPU refusals:${failed}")
endif()
