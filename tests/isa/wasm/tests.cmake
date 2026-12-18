# SPDX-License-Identifier: GPL-3.0-or-later
# wasm_regen is registered by tools/isagen/sources.cmake.
foreach(test enc sem fetch)
    add_test(NAME wasm_${test} COMMAND $<TARGET_FILE:ctil> @${xspe_ctil_optdir}/wasm_${test}.rsp
        --eval ${xspe_ctil_cache_args} ${XSPE_CORE} ${XSPE_WASM} ${CMAKE_CURRENT_LIST_DIR}/${test}.lisp)
endforeach()
xspe_lower_test(wasm ${XSPE_CORE} ${XSPE_WASM} ${CMAKE_CURRENT_LIST_DIR}/prog.lisp)
# the module reader (src/lib/wasmmod.lisp) on our own modules (wmods.lisp) and on broken copies, and the store
# (src/sys/wasm/link.lisp) linking one to another by name, each failing import rolled back; src/sys/wasm runs
# the ISA's executor (run.lisp), so its files come after the ISA's
set(wasm_saved ${XSPE_LISP})
set(XSPE_LISP)
include(${PROJECT_SOURCE_DIR}/src/sys/wasm/files.cmake)
set(wasm_sys ${XSPE_LISP})
set(XSPE_LISP ${wasm_saved})
xspe_eval_test(wasm_modread ${XSPE_CORE} ${XSPE_LIB} ${XSPE_WASM} ${wasm_sys} ${CMAKE_CURRENT_LIST_DIR}/wmods.lisp
    ${CMAKE_CURRENT_LIST_DIR}/modread.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
xspe_eval_test(wasm_link ${XSPE_CORE} ${XSPE_LIB} ${XSPE_WASM} ${wasm_sys} ${CMAKE_CURRENT_LIST_DIR}/wmods.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# the store's memories and tables: their bytes and elements, the segments writing them (a trap after allocation
# taking nothing back), memory.grow and its room
xspe_eval_test(wasm_segs ${XSPE_CORE} ${XSPE_LIB} ${XSPE_WASM} ${wasm_sys} ${CMAKE_CURRENT_LIST_DIR}/wmods.lisp
    ${CMAKE_CURRENT_LIST_DIR}/segs.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# running modules: calls, blocks, calls between instances, the WASI host functions, traps, the fuel
xspe_eval_test(wasm_wasi ${XSPE_CORE} ${XSPE_LIB} ${XSPE_WASM} ${wasm_sys} ${CMAKE_CURRENT_LIST_DIR}/wmods.lisp
    ${CMAKE_CURRENT_LIST_DIR}/wasi.lisp ${CMAKE_CURRENT_LIST_DIR}/run.lisp)
# the same, lowered to C (the runner, the WASI functions and the ISA's fetch in a kit's form), against its golden
# (the entry's 0 is the lowered program's [exit 0], as the eval's)
xspe_lower_run(lower_wasm_wasi lower_wasm_wasi GOLDEN ${XSPE_GOLDEN_DIR}/wasm_wasi.out ${XSPE_CORE} ${XSPE_LIB}
    ${XSPE_WASM} ${wasm_sys} ${CMAKE_CURRENT_LIST_DIR}/wmods.lisp ${CMAKE_CURRENT_LIST_DIR}/wasi.lisp)
