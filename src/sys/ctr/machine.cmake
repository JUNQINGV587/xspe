# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 3DS (README.md): its application CPU is the ARM11 MPCore running A32, T32 and T16 (src/isa/a32 as
# a guest, interpreted). The machine's own area (src/sys/ctr: the memory map and FCRAM's pages, the loader of CIA,
# NCSD, NCCH and 3DSX, the CPU's run loop, the stand-ins of the GPU's functions) has no family to share with;
# Horizon's kernel and its services (the SVCs, threads, handles, the IPC and the system's services) are an area
# of their own, sys/ctr/kernel: an HLE area (docs/design.md, "Build switches"), in the build with the hle switch
# on (XSPE_MODE=hle, the default). XSPE_MODE=lle leaves it out: the machine loads the program and runs it raw,
# up to its first SVC.
set(XSPE_GUESTS a32)
set(XSPE_MACHINE_INTERP ON)
# the CPU model: the ARM11 MPCore's ARMv6K is the model to come (src/isa/a32/model/arm11.lisp, the armold
# branch); until then the Cortex-A9's ARMv7-A (a9.lisp), a superset that runs what an ARMv6K program does,
# unless the user's -DXSPE_A32_MODEL says otherwise
if(NOT DEFINED CACHE{XSPE_A32_MODEL})
    set(XSPE_A32_MODEL a9 CACHE STRING "AArch32 CPU model: src/isa/a32/model/<model>.lisp (a57, a9)")
endif()
set(XSPE_MACHINE_MODES hle lle)
set(XSPE_MACHINE_AREAS sys/ctr/kernel)
set(XSPE_MACHINE_HLE_AREAS sys/ctr/kernel)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
