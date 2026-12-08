# SPDX-License-Identifier: GPL-3.0-or-later
# The C bitcode as a machine (src/sys/cbc/README.md, #214): the kit runs one
# program tools/xcc made (xcc --exe), its words recompiled onto the CPU host
# (src/isel/cbcx86.lisp, src/rec/cbcx86.lisp), its system calls answered by
# the resolute (src/isa/cbc/sys.lisp). No GPU, no display, no HLE.
set(XSPE_GUESTS cbc)
set(XSPE_MACHINE_MODES lle)
set(XSPE_MACHINE_REC cbc)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
# it runs an image in the bitcode's own memory (flags 0); the native one is an ahead-of-time object's
if(XSPE_CBC_NATIVE)
    message(FATAL_ERROR "XSPE_MACHINE=cbc with XSPE_CBC_NATIVE=ON: the machine runs an image in the bitcode's own "
        "memory (src/sys/cbc/README.md); the native memory mode is an ahead-of-time object's: -DXSPE_CBC_NATIVE=OFF")
endif()
