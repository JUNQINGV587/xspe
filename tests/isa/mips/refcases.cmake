# SPDX-License-Identifier: GPL-3.0-or-later
# Build a reference case generator (SRCS, a list: tests/isa/mips/gtediff.c
# or cpudiff.c, with xps1emu's sources it needs) with the host compiler CC,
# xps1emu's directory XPS1EMU on the include path and its GTE's exact paths
# (PSX_GTE_EXACT), and write its cases for ARGS (a list) to OUT, for the
# tests mips_gtediff and mips_cpudiff.
get_filename_component(dir ${OUT} DIRECTORY)
file(MAKE_DIRECTORY ${dir})
execute_process(COMMAND ${CC} -O1 -w -DPSX_GTE_EXACT -I${XPS1EMU} -o ${OUT}.gen ${SRCS}
    RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${SRCS} do not build against ${XPS1EMU}")
endif()
execute_process(COMMAND ${OUT}.gen ${ARGS} OUTPUT_FILE ${OUT} RESULT_VARIABLE rc)
if(NOT rc EQUAL 0)
    message(FATAL_ERROR "${OUT}.gen failed")
endif()
