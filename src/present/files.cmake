# SPDX-License-Identifier: GPL-3.0-or-later
# The presenter: the abstract graphics state on the build's GPU host, whatever
# GPU wrote it (src/present/README.md). On Vulkan (XSPE_GPU=vk) it needs the
# Vulkan and SPIR-V areas only; a GPU's own lowering is its pair with vk
# (src/isel/<gpu>vk*.lisp, loaded after it: the RSX's). On a 3dfx Voodoo
# (XSPE_GPU=voodoo) the same interface, its operations planned onto the card
# and the CPU host (vd*.lisp), loaded after src/isel. The texture cache
# (texcache.lisp) names no GPU and no host: both lists load it.
set(XSPE_PRESENT_VK
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/hosts.lisp
    ${CMAKE_CURRENT_LIST_DIR}/shader.lisp
    ${CMAKE_CURRENT_LIST_DIR}/frame.lisp
    ${CMAKE_CURRENT_LIST_DIR}/envshade.lisp
    ${CMAKE_CURRENT_LIST_DIR}/picture.lisp
    ${CMAKE_CURRENT_LIST_DIR}/sx.lisp
    ${CMAKE_CURRENT_LIST_DIR}/raster.lisp
    ${CMAKE_CURRENT_LIST_DIR}/texcache.lisp
    ${CMAKE_CURRENT_LIST_DIR}/input.lisp
    ${CMAKE_CURRENT_LIST_DIR}/detile.lisp)
set(XSPE_PRESENT_VD
    ${CMAKE_CURRENT_LIST_DIR}/vdpkg.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vdhosts.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vdframe.lisp
    ${CMAKE_CURRENT_LIST_DIR}/vdraster.lisp
    ${CMAKE_CURRENT_LIST_DIR}/texcache.lisp)
if(XSPE_GPU STREQUAL "voodoo")
    list(APPEND XSPE_LISP ${XSPE_PRESENT_VD})
else()
    list(APPEND XSPE_LISP ${XSPE_PRESENT_VK})
endif()
