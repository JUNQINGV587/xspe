# SPDX-License-Identifier: GPL-3.0-or-later
# Keys that changed their name, not their meaning. Called before NEW is declared, xspe_renamed_key(OLD NEW
# DEFAULT WHY) reads a value of OLD, given or left in a tree's cache, as if given as NEW (-DNEW=value: NEW's
# declaration types and documents it), says so naming both, and takes OLD out of the cache, so the note shows
# once. OLD at DEFAULT, which every tree's cache kept from the old option, carries nothing given and leaves
# without a note. OLD and NEW given with two values are refused, naming both.
include_guard(GLOBAL)
function(xspe_renamed_key old new default why)
    if(NOT DEFINED CACHE{${old}})
        return()
    endif()
    set(given "$CACHE{${old}}")
    if(NOT given STREQUAL default)
        if(DEFINED CACHE{${new}} AND NOT "$CACHE{${new}}" STREQUAL given)
            message(FATAL_ERROR "${old}=${given} is the old name of ${new} (${why}), and ${new}=$CACHE{${new}} is "
                "given too: keep one (-U${old} drops the old key)")
        endif()
        set(${new} "${given}" CACHE STRING "" FORCE)
        set_property(CACHE ${new} PROPERTY TYPE UNINITIALIZED)
        message(NOTICE "${old}=${given} is read as ${new}=${given}: ${why}. ${old} leaves the cache.")
    endif()
    unset(${old} CACHE)
endfunction()

macro(xspe_renamed_keys)
    set(xr_why "sm* names NVIDIA's ISAs, so the Game Boy's CPU is gbsm83")
    xspe_renamed_key(XSPE_SM83_SST XSPE_GBSM83_SST OFF "${xr_why}")
    xspe_renamed_key(XSPE_SST_SM83_DIR XSPE_SST_GBSM83_DIR "" "${xr_why}")
endmacro()
