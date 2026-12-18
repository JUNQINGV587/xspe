# SPDX-License-Identifier: GPL-3.0-or-later
# The WebAssembly machine (src/sys/wasm), in a build of it (XSPE_MACHINE=wasm): the kit runs modules that
# mkmods.lisp writes first, lowered (wasm_kit_mods; no module is in git), each run's text and exit status
# checked by kit.cmake:
#  - wasm_kit_hello: hello.wasm's _start prints through fd_write, then its argument after the module's path
#    (args_get), then proc_exit 7: the exit status 7 (a fault's is 3);
#  - wasm_kit_invoke: --invoke answer, its result said, the exit status 0;
#  - wasm_kit_trap: --invoke div0, a division by zero: a fault said with the trap's kind;
#  - wasm_kit_noexport: --invoke of a name the module does not export: a fault that names it;
#  - wasm_kit_badimp: an import WASI preview 1 here does not give: the instantiation's refusal names it;
#  - wasm_kit_add, wasm_kit_add_neg: --invoke add with its two arguments after --, its i32 result signed;
#  - wasm_kit_add_count: one argument for two parameters, refused with both counts;
#  - wasm_kit_cat: cat.wasm copies --input's bytes (fd_read) to the console (fd_write).
if(XSPE_MACHINE STREQUAL "wasm" AND TARGET ${XSPE_PREFIX})
    set(wk_out ${CMAKE_CURRENT_BINARY_DIR}/wasmkit)
    file(MAKE_DIRECTORY ${wk_out})
    set(wk_sys)
    block(PROPAGATE wk_sys)
        set(XSPE_LISP)
        include(${PROJECT_SOURCE_DIR}/src/sys/wasm/files.cmake)
        set(wk_sys ${XSPE_LISP})
    endblock()
    xspe_lower_run(wasm_kit_mods wasm_kit_mods NO_ECL ${XSPE_CORE} ${XSPE_LIB} ${XSPE_WASM} ${wk_sys}
        ${PROJECT_SOURCE_DIR}/tests/isa/wasm/wmods.lisp ${CMAKE_CURRENT_LIST_DIR}/mkmods.lisp ARGS ${wk_out}/)
    set_tests_properties(wasm_kit_mods PROPERTIES FIXTURES_SETUP wasm_kit_mods)
    set(wk_kit "-DKIT=$<TARGET_FILE:${XSPE_PREFIX}>;--no-gpu;--deterministic;--log;1")
    function(wasm_kit name rc want)
        add_test(NAME ${name} COMMAND ${CMAKE_COMMAND} ${wk_kit} "-DARGS=${ARGN}" "-DWANT=${want}" -DRC=${rc}
            -P ${CMAKE_CURRENT_LIST_DIR}/kit.cmake)
        set_tests_properties(${name} PROPERTIES FIXTURES_REQUIRED wasm_kit_mods)
    endfunction()
    wasm_kit(wasm_kit_hello 7 "hello, wasm\nx=1" ${wk_out}/hello.wasm -- x=1)
    wasm_kit(wasm_kit_invoke 0 "result 0 42\n" --invoke answer ${wk_out}/hello.wasm)
    wasm_kit(wasm_kit_trap fault "wasm: trap 3 \\(integer divide by zero\\)" --invoke div0 ${wk_out}/hello.wasm)
    wasm_kit(wasm_kit_noexport fault "the module exports no function nothing" --invoke nothing
        ${wk_out}/hello.wasm)
    wasm_kit(wasm_kit_badimp fault
        "import 0 \\(wasi_snapshot_preview1 random_get\\) is no export of WASI preview 1 here" ${wk_out}/badimp.wasm)
    wasm_kit(wasm_kit_add 0 "result 0 42\n" --invoke add ${wk_out}/hello.wasm -- 2 40)
    wasm_kit(wasm_kit_add_neg 0 "result 0 -2\n" --invoke add ${wk_out}/hello.wasm -- -1 -1)
    wasm_kit(wasm_kit_add_count fault "the export takes 2 arguments, 1 given" --invoke add ${wk_out}/hello.wasm -- 5)
    file(WRITE ${wk_out}/in.txt "abc\nxyz")
    wasm_kit(wasm_kit_cat 0 "abc\nxyz" --input ${wk_out}/in.txt ${wk_out}/cat.wasm)
endif()
