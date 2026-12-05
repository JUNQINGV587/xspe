# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 3DS (src/sys/ctr), in a build of it (XSPE_MACHINE=ctr):
# - ctr_ipc_regen (XSPE_REGEN): the committed interface table (src/sys/ctr/ipc/gen/ifaces.lisp) against a fresh
#   run of tools/swipcgen --ctr on the .swipc files xspe keeps (cmake/ctr.cmake), with the Switch's regen.cmake.
if(XSPE_MACHINE STREQUAL "ctr" AND XSPE_REGEN AND TARGET swipcgen)
    add_test(NAME ctr_ipc_regen
        COMMAND ${CMAKE_COMMAND} -DSWIPCGEN=$<TARGET_FILE:swipcgen> "-DARGS=${XSPE_CTR_SWIPCGEN_ARGS}"
            -DOUT=${CMAKE_CURRENT_BINARY_DIR}/ctr-swipcgen
            -DREF=${PROJECT_SOURCE_DIR}/src/sys/ctr/ipc/gen/ifaces.lisp
            -P ${PROJECT_SOURCE_DIR}/tests/sys/horizon/regen.cmake)
endif()
# The LCDs' glue (src/sys/ctr/gpulcd.lisp, with lcdfix.lisp standing in for the presenter's picture, so no
# machine build is needed): frame buffers given by their virtual addresses, as GSP's SetBufferSwap takes them,
# shown at a vblank in the picture's layout.
set(ctr_t ${CMAKE_CURRENT_LIST_DIR})
set(ctr_src ${PROJECT_SOURCE_DIR}/src/sys/ctr)
xspe_eval_test(ctr_lcd_fb ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${XSPE_PICA} ${ctr_t}/lcdfix.lisp
    ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp ${ctr_src}/gpu.lisp ${ctr_src}/gpulcd.lisp
    ${ctr_t}/lcdfb.lisp)
# The Y2R engine (src/sys/ctr/y2r.lisp) on pictures of our own: the input formats, the layouts, the rotations,
# an output with gaps, a stream it refuses.
xspe_eval_test(ctr_y2r ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${XSPE_PICA}
    ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp ${ctr_src}/y2r.lisp ${ctr_t}/y2rconv.lisp)
# FCRAM at its linear address and at each mapping (src/sys/ctr/mem.lisp on core's HOST-FMEM-ALIAS): the loader's
# and the heap's pages, ControlMemory MAP and UNMAP with their refusals and their table of 16, a memory block at a
# second address, the aliases made again after a state load, FREE. The reference evaluated, and the unix
# resolute's memory with no file behind it.
set(ctr_alias ${XSPE_CORE} ${XSPE_LIB} ${XSPE_A32} ${ctr_src}/package.lisp ${ctr_src}/params.lisp ${ctr_src}/mem.lisp
    ${ctr_t}/ctralias.lisp)
xspe_eval_test(ctr_alias ${ctr_alias} ${ctr_t}/aliasr.lisp)
xspe_lower_run(lower_ctr_alias ctr_alias ${ctr_alias})
