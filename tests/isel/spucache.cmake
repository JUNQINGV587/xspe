# SPDX-License-Identifier: GPL-3.0-or-later
# isel_spucache: SPU-X86-TILINGS-OF (src/isel/spux86.lisp) through a search cache of its own, twice: the
# first evaluation searches each of the two asks of one instruction list (the second's digest holds what the
# first read), the second evaluation searches none; two entries kept. tests/isel/spucache.lisp says what each
# run prints.
# cmake -DCTIL=<ctil> "-DINPUT=files..." -DOUT=<dir> -P spucache.cmake
file(REMOVE_RECURSE ${OUT})
file(MAKE_DIRECTORY ${OUT}/cache)
set(report "")
foreach(run 1 2)
    set(ENV{XSPE_SEARCH_CACHE} "${OUT}/cache")
    execute_process(COMMAND ${CTIL} --eval ${INPUT} OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
    file(GLOB kept ${OUT}/cache/*)
    list(LENGTH kept n)
    set(report "${report}${out}${err}[exit ${rc}] entries kept: ${n}\n")
endforeach()
set(line "for 2 instructions asked twice; the plans read back the same")
set(want "spu: searched 2 ${line}\n[exit 0] entries kept: 2\nspu: searched 0 ${line}\n[exit 0] entries kept: 2\n")
if(NOT report STREQUAL want)
    message(FATAL_ERROR "isel_spucache:\n${report}\nnot:\n${want}")
endif()
message("${report}")
