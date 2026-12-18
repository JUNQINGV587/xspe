# WebAssembly

`ISA.WASM` describes a guest stack ISA. With `XSPE_REGEN=ON`, the
`wasm-regen` target joins the binary and text grammars of [WASM3] by
SpecTec constructor and reads the atomic instruction table of [WASMTH].
The 499 core productions include SIMD, relaxed SIMD, GC, reference
types, bulk memory, tail calls and exception handling. Threads add 67.
Each production supplies the encoding, operands and effect constructor.
No guest and host pair is required.

`wasm-assemble` takes a mnemonic and immediate arguments. A memory
argument is a list of alignment exponent, offset and optional memory
index. Integer constants are signed. Floating constants and vectors are
raw bits. `wasm-read` returns the name, operands, next byte position and
instruction word. The low byte of the word holds the opcode. The high
32 bits hold the unsigned LEB128 suffix. The word width does not limit
the size of an encoded instruction.

`wasm-execute` applies one normalised instruction. `wasm-fetch` reads
one instruction from guest memory and binds its immediates as
`wasm-read` and the reference runner do, in the static subset, for a
runner in a kit (`src/sys/wasm/run.lisp`). `wasm-run` is a Lisp
reference runner for validated expressions. It resolves labels and
binds immediate fields. An instance has one 32-bit linear memory, at
`mem-base` in guest memory (0 by default), one
table, one data segment and one element segment. The caller supplies
their limits and initial contents. The stack has 1024 slots. Locals,
globals and type indices each have 256 entries. The 8192-slot heap
uses exact type tags and one storage width per aggregate type. It
does not reclaim objects or resolve declared subtype hierarchies.

The module reader is `src/lib/wasmmod.lisp` and the store of instances, with the runner that gives calls their
frames, `src/sys/wasm`. There is no validator or thread scheduler.
Calls, returns, throws and blocking waits give named exits. Indexed
block signatures, non-empty catch tables and additional instances
give an instance exit. Atomic effects assume serial execution with
no other waiting agents. The model does not run concurrent modules.

Run `ctest -R wasm` for the encoding, fetch, expression and C lowering tests.
With regeneration on, this also compares the generated file byte for byte.
