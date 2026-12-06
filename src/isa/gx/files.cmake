# SPDX-License-Identifier: GPL-3.0-or-later
# The GameCube's graphics processor as an ISA (src/isa/gx/README.md): the command stream and its
# CP, XF and BP registers, the vertices and their transform, the reference rasterizer with the TEV
# and the pixel engine into the EFB, the textures, the EFB's copies.
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/state.lisp
    ${CMAKE_CURRENT_LIST_DIR}/tex.lisp
    ${CMAKE_CURRENT_LIST_DIR}/raster.lisp
    ${CMAKE_CURRENT_LIST_DIR}/derive.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vtx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/copy.lisp
    ${CMAKE_CURRENT_LIST_DIR}/cmd.lisp)
