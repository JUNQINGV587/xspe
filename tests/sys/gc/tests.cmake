# SPDX-License-Identifier: GPL-3.0-or-later
# The GameCube machine (src/sys/gc), in a build of it (XSPE_MACHINE=gc: its CPU's accesses go
# through its memory map, src/isa/ppc/bus.lisp): the devices on hand-made cases (gc_dev), and the
# machine as a program, evaluated and lowered (gc_low, lower_gc_low): a DOL of ours boots as the
# IPL leaves one, draws its XFB and takes the VI's and the decrementer's interrupts.
if(XSPE_MACHINE STREQUAL "gc")
    set(gc_t ${CMAKE_CURRENT_LIST_DIR})
    set(gc_lisp ${XSPE_CORE} ${XSPE_BUILD_LISP} ${XSPE_LIB} ${XSPE_PPC_MACHINE} ${XSPE_GX} ${XSPE_GC})
    xspe_eval_test(gc_dev ${gc_lisp} ${gc_t}/dev.lisp)
    xspe_eval_test(gc_low ${gc_lisp} ${gc_t}/low.lisp ${gc_t}/run.lisp)
    xspe_lower_test(gc_low ${gc_lisp} ${gc_t}/low.lisp)
endif()
