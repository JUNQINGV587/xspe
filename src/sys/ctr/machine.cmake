# SPDX-License-Identifier: GPL-3.0-or-later
# The Nintendo 3DS (README.md): its application CPU is the ARM11 MPCore running A32, T32 and T16 (src/isa/a32 as
# a guest, recompiled to x86-64 by default, the pair a32x86; -DXSPE_MACHINE_INTERP=ON or --interp interprets). The machine's own area (src/sys/ctr: the memory map and FCRAM's pages, the loader of CIA,
# NCSD, NCCH and 3DSX, the CPU's run loop, the GPU: src/isa/pica as a guest, drawn by the pair src/isel/picavk.lisp) has no family to share with;
# Horizon's kernel and its services (the SVCs, threads, handles, the IPC and the system's services) are an area
# of their own, sys/ctr/kernel: an HLE area (docs/design.md, "Build switches"), in the build with the hle switch
# on (XSPE_MODE=hle, the default). XSPE_MODE=lle leaves it out: the machine loads the program and runs it raw,
# up to its first SVC.
set(XSPE_GUESTS a32 pica)
# the guest whose recompiler runs the CPU (cmake/switch.cmake): A32's, src/rec/a32<host>.lisp
set(XSPE_MACHINE_REC a32)
# the CPU model: the ARM11 MPCore's ARMv6K with VFPv2 and its CP15 (src/isa/a32/model/arm11.lisp), unless the
# user's -DXSPE_A32_MODELS says otherwise
if(NOT DEFINED CACHE{XSPE_A32_MODELS})
    set(XSPE_A32_MODELS arm11 CACHE STRING "AArch32 CPU models: src/isa/a32/model/<model>.lisp, a list (cmake/models.cmake)")
endif()
xspe_isa_old_model(a32 XSPE_A32_MODEL)
set(XSPE_MACHINE_MODES hle lle)
# the main CPU's model, which a window's title names after the machine (cmake/switch.cmake): the ARM11's model
list(GET XSPE_A32_MODELS 0 XSPE_MACHINE_CPU)
# the network state's sockets (src/lib/net.lisp): soc:U's descriptors, 1 to 32, 32
set(XSPE_MACHINE_NET_SOCKETS 32)
set(XSPE_MACHINE_AREAS sys/ctr/kernel)
set(XSPE_MACHINE_HLE_AREAS sys/ctr/kernel)
# the binary only: the entry
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
