# SPDX-License-Identifier: GPL-3.0-or-later
# WebAssembly as a machine (src/sys/wasm/README.md, #2032): the kit runs one
# binary module, a WASI command, on the ISA's executor (src/isa/wasm) through
# the store of instances (link.lisp, run.lisp), its WASI preview 1 imports
# answered by the host (wasi.lisp). No GPU, no display, no recompiler.
# the machine's short name, its maker and its kind, for the front ends (docs/machines.md, "The names")
set(XSPE_MACHINE_NAME "WebAssembly")
set(XSPE_MACHINE_KIND program)
set(XSPE_GUESTS wasm)
set(XSPE_MACHINE_MODES lle)
set(XSPE_MACHINE_MAIN ${CMAKE_CURRENT_LIST_DIR}/main.lisp)
