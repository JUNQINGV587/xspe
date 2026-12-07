# SPDX-License-Identifier: GPL-3.0-or-later
# The recompiler pairs of a machine onto a CPU host (cmake/switch.cmake, docs/rec.md): of the guests its
# machine.cmake names in XSPE_MACHINE_REC, each one whose register map onto the host is in src/rec
# (<guest><host>m.lisp, its DEFINE-REGMAP: what declares the pair to the recompiler, and the file src/rec/files.cmake
# always loads for it) is a pair, <guest><host>. The pair's glue may be its own file (<guest><host>.lisp) or the
# guest's for every host (mips.lisp): neither says whether the pair is there.
#   xspe_rec_pairs(OUT RECDIR HOST GUEST...)  OUT: the pairs, in the guests' order
# The test cmake_rec_pairs (tests/cmake/rec_pairs.cmake) runs it on every machine that names XSPE_MACHINE_REC.
function(xspe_rec_pairs out recdir host)
    set(pairs)
    foreach(guest ${ARGN})
        if(EXISTS ${recdir}/${guest}${host}m.lisp)
            list(APPEND pairs ${guest}${host})
        endif()
    endforeach()
    set(${out} ${pairs} PARENT_SCOPE)
endfunction()
