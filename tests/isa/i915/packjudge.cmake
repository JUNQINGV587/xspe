# SPDX-License-Identifier: GPL-3.0-or-later
# The model's genxml tables against Mesa's pack functions: gen_pack_header.py writes pack.h from the generation's
# genxml file, packjudge.lisp (run by ctil) writes the C program that packs every element and compares.
# cmake -DCTIL=... -DCC=... -DPYTHON=... -DMESA=<Mesa's tree> -DXML=gen90.xml -DINPUT="files" -DOUT=dir -P packjudge.cmake
file(MAKE_DIRECTORY ${OUT})
# no __pycache__ in Mesa's tree
execute_process(COMMAND ${CMAKE_COMMAND} -E env PYTHONDONTWRITEBYTECODE=1 ${PYTHON} ${MESA}/src/intel/genxml/gen_pack_header.py ${MESA}/src/intel/genxml/${XML}
        --engines=render,blitter,compute,video --pack --unpack
    WORKING_DIRECTORY ${OUT} OUTPUT_FILE ${OUT}/pack.h ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gen_pack_header.py failed (${rc}): ${err}")
endif()
# its C unpack functions (Mesa compiles only the OpenCL ones) take FILE *fp first but call a struct field's
# unpack without it: the calls get the fp they have
file(READ ${OUT}/pack.h pack)
string(REGEX REPLACE "_unpack\\(&cl\\[" "_unpack(fp, &cl[" pack "${pack}")
file(WRITE ${OUT}/pack.h "${pack}")
execute_process(COMMAND ${CTIL} --eval ${INPUT} OUTPUT_FILE ${OUT}/packjudge.c ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "ctil failed (${rc}): ${err}")
endif()
# NDEBUG: the pack's asserts (a nonzero field, a dont_use value) are not what is judged
execute_process(COMMAND ${CC} -std=gnu11 -O0 -DNDEBUG -I${OUT} -I${MESA}/src -I${MESA}/include -I${MESA}/src/intel/genxml
        -I${MESA}/src/util ${OUT}/packjudge.c -lm -o ${OUT}/packjudge
    ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "compiling the pack checks failed: ${err}")
endif()
execute_process(COMMAND ${OUT}/packjudge OUTPUT_VARIABLE out RESULT_VARIABLE rc)
message(STATUS "${out}")
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "the tables differ from Mesa's pack functions:\n${out}")
endif()
