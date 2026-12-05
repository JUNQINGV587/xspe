# SPDX-License-Identifier: GPL-3.0-or-later
# What of the window the binary gets (cmake/kit.cmake), and what is said when a part is left out: SDL 3 (the
# window, input and audio: the sdl3 resolute) and rsvg-convert (the window's icon, dist/mascot.svg, cmake/icon.cmake).
# A part the build asks for and cannot have is a warning that names the value it found, never a quiet build
# without it; XSPE_WITH_SDL3=OFF leaves the window out and says nothing.
# xspe_window_check(<sdl3 var> <icon var> <warnings var> <with sdl3> <sdl3 include> <sdl3 library> <rsvg-convert>)
function(xspe_window_check sdl3_var icon_var warn_var with inc lib rsvg)
    set(sdl3 OFF)
    set(icon OFF)
    set(warn "")
    if(with AND inc AND lib)
        set(sdl3 ON)
        if(rsvg)
            set(icon ON)
        else()
            list(APPEND warn "rsvg-convert (librsvg) was not found (XSPE_RSVG_CONVERT=${rsvg}): the window opens with the desktop's default icon, not dist/mascot.svg")
        endif()
    elseif(with)
        list(APPEND warn "XSPE_WITH_SDL3 is ON but SDL 3 was not found (XSPE_SDL3_INCLUDE=${inc}, XSPE_SDL3_LIBRARY=${lib}): the binary is built with no window, input or audio")
    endif()
    set(${sdl3_var} ${sdl3} PARENT_SCOPE)
    set(${icon_var} ${icon} PARENT_SCOPE)
    set(${warn_var} "${warn}" PARENT_SCOPE)
endfunction()
