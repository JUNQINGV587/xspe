# SPDX-License-Identifier: GPL-3.0-or-later
# The golden-file check the test scripts share (included, not run).
#
# golden_check(<text> <expected>) compares <text> with the file <expected>,
# or, when the script runs with -DACCEPT=ON, writes it there instead.
# Before either, the host-specific parts of <text> are normalised: the
# build directory (-DBIN=...) becomes <bin>, then the source tree
# (-DSRC=...) becomes <src>, so that golden files do not depend on where
# the checkout lives; and the line number after a <src> file in a message
# (ctil's "<src>/src/core/mem.lisp:237:") becomes <line>, so that an edit
# above that line does not change the golden file. A mismatch leaves what
# came out in <expected>.got under the build directory's tests/golden, or,
# with -DGOT=<name>, in <name>.got there: a test that shares another's
# golden file names its own, or the other's pass removes what it left.
function(golden_check text expected)
    if(BIN)
        string(REPLACE "${BIN}" "<bin>" text "${text}")
    endif()
    if(SRC)
        string(REPLACE "${SRC}" "<src>" text "${text}")
        string(REGEX REPLACE "(<src>/[^:\n ]+):[0-9]+:" "\\1:<line>:" text "${text}")
    endif()
    if(ACCEPT)
        file(WRITE "${expected}" "${text}")
        message("accepted ${expected}")
        return()
    endif()
    get_filename_component(gname "${expected}" NAME)
    if(GOT)
        set(gname "${GOT}")
    endif()
    if(BIN)
        set(got "${BIN}/tests/golden/${gname}.got")
    else()
        set(got "${expected}.got")
    endif()
    if(NOT EXISTS "${expected}")
        file(WRITE "${got}" "${text}")
        message(FATAL_ERROR "no golden file ${expected} (got: ${got}); "
            "configure with -DXSPE_ACCEPT=ON and run the test to write it")
    endif()
    file(READ "${expected}" want)
    if(NOT text STREQUAL want)
        file(WRITE "${got}" "${text}")
        message(FATAL_ERROR "output differs from ${expected}\n  got: ${got}\n  diff -u ${expected} ${got}")
    endif()
    file(REMOVE "${got}")
endfunction()
