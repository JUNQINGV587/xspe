# SPDX-License-Identifier: GPL-3.0-or-later
# i386host.cmake: the C of a build whose CPU host is IA-32 (XSPE_HOST=i386, src/isa/i386), included by
# cmake/kit.cmake. The binary is 32-bit (-m32), for the model's processor (-march=XSPE_I386_MARCH,
# src/isa/i386/files.cmake), and its guest memory is one of the layouts of the unix resolute
# (tools/ctil/resolute/unix/unix.h):
#
#   XSPE_HOST_MEM=window   (the default) XSPE_HOST_MEM_WINDOW bytes, 1 GiB by default, reserved where
#                          the system puts them; an offset past them stops the program. It needs nothing
#                          of the host's own layout, so it works on every system and for every machine
#                          whose offsets (after the host map, XSPE_HOST_MAP) stay under the window.
#   XSPE_HOST_MEM=regions  the 256 MiB regions of XSPE_HOST_MEM_REGIONS (a mask, bit r for offsets
#                          r << 28 ..) mapped at their own address, each with MAP_FIXED; refused at start
#                          when the host has something there. All 4 GiB of offsets but the host's own:
#                          for a machine whose layout (and an XOR host map) keeps away from them.
set(XSPE_HOST_MEM window CACHE STRING "an i386 host's guest memory: window or regions (cmake/i386host.cmake)")
set_property(CACHE XSPE_HOST_MEM PROPERTY STRINGS window regions)
set(XSPE_HOST_MEM_WINDOW 1073741824 CACHE STRING "XSPE_HOST_MEM=window: its bytes (a power of two)")
set(XSPE_HOST_MEM_REGIONS 0x7FFE CACHE STRING "XSPE_HOST_MEM=regions: the mask of 256 MiB regions")
set(XSPE_HOST_C_FLAGS -m32 -march=${XSPE_I386_MARCH})
if(XSPE_HOST_MEM STREQUAL "window")
    list(APPEND XSPE_HOST_C_FLAGS -DCTIL_MEM_WINDOW=${XSPE_HOST_MEM_WINDOW}u)
elseif(XSPE_HOST_MEM STREQUAL "regions")
    list(APPEND XSPE_HOST_C_FLAGS -DCTIL_MEM_REGIONS=${XSPE_HOST_MEM_REGIONS})
else()
    message(FATAL_ERROR "XSPE_HOST_MEM=${XSPE_HOST_MEM}: window or regions")
endif()
set(XSPE_HOST_LINK_FLAGS -m32)
# no 32-bit Vulkan loader, SDL 3 or FFmpeg here: the binary runs with --no-gpu (resolute/nogpu)
set(XSPE_WITH_VULKAN OFF CACHE BOOL "the binary has the Vulkan presenter (OFF: resolute/nogpu, --no-gpu only)" FORCE)
set(XSPE_WITH_SDL3 OFF CACHE BOOL "" FORCE)
set(XSPE_WITH_FFMPEG OFF CACHE BOOL "" FORCE)
