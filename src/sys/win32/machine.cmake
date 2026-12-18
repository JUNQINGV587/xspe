# SPDX-License-Identifier: GPL-3.0-or-later
# Windows x64 (src/os/win32/README.md): a program is an x86-64 PE32+
# executable that imports Windows' DLLs. Its CPU is x86-64 (src/isa/x86 as
# a guest, interpreted), run by the shared x86-64 area (src/sys/x64,
# XSPE_MACHINE_BASE: the CPU, the PE32+ loader) with this machine's
# parameters (params.lisp). The Windows OS/HLE layer (src/os/win32: the
# virtual DLLs, one file a DLL) comes next, then the process (os/win32/nt:
# the memory map, the DLL manager and its dispatch, the PEB and the TEBs,
# the start), both HLE areas. A DLL found in an override directory
# (--dll-dir) takes the place of the virtual DLL of its name.
# the machine's short name, its maker and its kind, for the front ends (docs/machines.md, "The names")
set(XSPE_MACHINE_NAME "Windows programs")
set(XSPE_MACHINE_MAKER "Microsoft")
set(XSPE_MACHINE_KIND program)
# Direct3D 12 is a guest too (src/isa/dx12): a program's d3d12.dll and dxgi.dll calls are virtual
# (src/os/win32/d3d, with --dll-override all,-d3d12.dll,-dxgi.dll when Wine's DLLs are loaded) and change the
# abstract graphics state, which the presenter draws (src/sys/win32/w32gfx: the frame hooks, by GPU host)
set(XSPE_GUESTS x86 dx12)
# the Direct3D 12 model: a base one, a feature level of Windows' D3D12 (model/fl12_0, fl12_1, fl12_2), never the
# Xbox's D3D12.X (xs12); src/isa/dx12/files.cmake reads it from the cache
if(NOT DEFINED CACHE{XSPE_DX12_MODEL})
    set(XSPE_DX12_MODEL fl12_0 CACHE STRING "Direct3D 12 model: src/isa/dx12/model/<model>.lisp")
endif()
if(XSPE_DX12_MODEL STREQUAL "xs12")
    message(FATAL_ERROR "XSPE_DX12_MODEL=xs12 is the Xbox's D3D12.X: a Windows program has a base model (fl12_0, fl12_1, fl12_2)")
endif()
set(XSPE_MACHINE_BASE sys/x64)
set(XSPE_X64_PARAMS ${CMAKE_CURRENT_LIST_DIR}/params.lisp)
# a Windows x64 process's space is 128 TiB, and a program reserves past 4 GiB (a Unity player's heaps are 512 MiB
# blocks): the guest memory is the wide one, 39 bits (cmake/switch.cmake, XSPE_MEM_WIDE; src/os/win32/nt/vm.lisp)
set(XSPE_MEM_WIDE ON)
# every guest load, store and fetch through the page rights of the process's regions (src/os/win32/nt/vmpage.lisp)
set(XSPE_X86_BUS ON)
set(XSPE_MACHINE_MODES hle)
set(XSPE_MACHINE_AREAS os/win32 os/win32/d3d os/win32/nt sys/win32/w32gfx)
set(XSPE_MACHINE_HLE_AREAS os/win32 os/win32/d3d os/win32/nt sys/win32/w32gfx)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
# the calling convention its programs are compiled to (src/core/abi.lisp): Microsoft x64
set(XSPE_MACHINE_ABI win64)
