# SPDX-License-Identifier: GPL-3.0-or-later
# The Direct3D 12 and DXGI COM bridge of the Windows layer: the objects and the refusals (d3dobj), the vtables (d3dvt,
# after d3dobj for its allocator and thunks), each resource's record and memory (d3dres), the device, queue, fence, heap and resource methods (d3ddev), the command
# list's clear (d3dlist), the descriptors (d3ddesc), root signatures and heaps (d3droot), pipeline states (d3dpso), the recorded commands (d3dcmd) and the DXGI factory, adapter and swap chain (dxgi). The exports and the vtable slots are in
# dll/d3d12.lisp and dll/dxgi.lisp (read before the dispatch: the thunks are made there).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/d3dobj.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3dvt.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3dres.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3ddev.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3ddesc.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3droot.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3dpso.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3dlist.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3dcmd.lisp
    ${CMAKE_CURRENT_LIST_DIR}/dxgi.lisp
    ${CMAKE_CURRENT_LIST_DIR}/d3d11.lisp
)
