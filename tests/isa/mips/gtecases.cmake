# SPDX-License-Identifier: GPL-3.0-or-later
# Build tests/isa/mips/gtediff.c against xps1emu's gte.c (XPS1EMU, a
# directory) with the host compiler CC and write N random GTE cases (SEED)
# to OUT, for the test mips_gtediff.
get_filename_component(dir ${OUT} DIRECTORY)
file(MAKE_DIRECTORY ${dir})
execute_process(COMMAND ${CC} -O1 -w -I${XPS1EMU} -o ${OUT}.gen ${SRC}
    RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gtediff.c does not build against ${XPS1EMU}")
endif()
execute_process(COMMAND ${OUT}.gen ${N} ${SEED} OUTPUT_FILE ${OUT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "gtediff failed")
endif()
