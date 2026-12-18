# SPDX-License-Identifier: GPL-3.0-or-later
# The Windows machine's Direct3D 12 frame hooks, by GPU host (src/os/win32/d3d calls them): on the shared presenter
# when the GPU host has one of the Vulkan kind, else none (the clears and presents are counted, nothing is shown).
if(XSPE_GPU_HAS_VK)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/gpupres.lisp)
else()
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/gpunone.lisp)
endif()
