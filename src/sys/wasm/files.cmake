# SPDX-License-Identifier: GPL-3.0-or-later
# WebAssembly modules as a machine runs them (src/sys/wasm/README.md): the store of instances and their links,
# around the module reader (src/lib/wasmmod.lisp), and their code run on the ISA's executor (after src/isa/wasm's
# files). No machine yet (#2032): the tests load these files (tests/isa/wasm/tests.cmake).
list(APPEND XSPE_LISP
    ${CMAKE_CURRENT_LIST_DIR}/package.lisp
    ${CMAKE_CURRENT_LIST_DIR}/link.lisp
    ${CMAKE_CURRENT_LIST_DIR}/run.lisp
    ${CMAKE_CURRENT_LIST_DIR}/wasi.lisp)
