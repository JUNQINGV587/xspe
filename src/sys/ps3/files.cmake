# SPDX-License-Identifier: GPL-3.0-or-later
# The PS3's glue to the generic areas: its GPU's events to the presenter, by what the presenter takes
# (src/present/files.cmake's XSPE_PRESENT_* capabilities)
if(XSPE_PRESENT_SWRASTER)
    # the software rasterizer's state, vertices and triangles (raster.lisp): on the CPU, or drawn by an AMD GPU's
    # RDNA wave32 compute (am3d.lisp) or an Adreno (a8raster.lisp)
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/raster.lisp)
    # its programs as grv graphs (rsxgrv.lisp, the hooks rastergrv.lisp) where the host compiles them: the GPU's
    # fragment programs, or the CPU's vector code on the rasterizer's lanes (src/present/swlanes.lisp) where the build
    # has the CPU back end
    if(XSPE_PRESENT_GRV_FP OR XSPE_GRVX64)
        list(APPEND XSPE_LISP ${PROJECT_SOURCE_DIR}/src/isel/rsxgrv.lisp)
        if(XSPE_GRVX64)
            list(APPEND XSPE_LISP ${XSPE_PRESENT_SWLANES})
        endif()
        list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/rastergrv.lisp)
    endif()
elseif(XSPE_PRESENT_CLEARS_ONLY)
    # the neutral interface's clears and pictures, draws counted (presentgen.lisp): Metal, D3DKMT, the i915's fills
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/presentgen.lisp)
else()
    list(APPEND XSPE_LISP ${CMAKE_CURRENT_LIST_DIR}/present.lisp)
endif()
# the RSX's local memory, where the host writes the surfaces in place: LV2 gives its place, so after LV2, before
# main.lisp
if(XSPE_PRESENT_GUEST_MEMORY)
    list(INSERT XSPE_MACHINE_MAIN 0 ${CMAKE_CURRENT_LIST_DIR}/localmem.lisp)
endif()
# the entry's uses of the recompiler (recglue.lisp), or norec.lisp in their place when the guests run in their
# interpreters only (XSPE_MACHINE_INTERP, decided by now: cmake/switch.cmake)
if(XSPE_MACHINE_INTERP)
    list(INSERT XSPE_MACHINE_MAIN 0 ${CMAKE_CURRENT_LIST_DIR}/norec.lisp)
else()
    list(INSERT XSPE_MACHINE_MAIN 0 ${CMAKE_CURRENT_LIST_DIR}/recglue.lisp)
endif()
