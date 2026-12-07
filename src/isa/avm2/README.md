# src/isa/avm2: ActionScript 3 Virtual Machine (AVM2)

Package `ISA.AVM2`. ActionScript 3 (ABC v46.16) bytecode as a guest ISA, from [AVM2] chapters 2 through 5 (`docs/refs.md`).

## Files

| File | Contents |
| --- | --- |
| `optab.lisp` | The AVM2 opcode table (`#x01`..`#xF3`) and operand shapes. |
| `state.lisp` | Tagged frame/operand stack, scope stack, heap object model, normalized `defisa`/`defregs`/`defcontrol`/`defmem`/`defexceptions`. |
| `defavm2.lisp` | `defavm2` macro and ABC operand readers. |
| `stack.lisp` | Stack operations, constant pushes, locals, debug no-ops. |
| `arith.lisp` | Arithmetic, bitwise, comparisons and ECMA/AS3 conversions. |
| `flow.lisp` | Branches, `lookupswitch`, frame return, exception delivery. |
| `object.lisp` | Scope stack, objects, arrays, slots, and runtime-resolved multiname/call boundaries. |
| `exec.lisp` | Variable-length AVM2 decoder, executor, step and run loop. |
| `asm.lisp` | Compile-time AVM2 assembler, ABC v46.16 builder, and `FWS` SWF wrapper for tests. |

## Gaps

- Exception table search (`avm2-deliver`) is not implemented yet: any thrown exception halts with `+HALT-UNCAUGHT+`.
- Multiname lookups (`findpropstrict`, `getlex`, `getproperty`, `setproperty`, `callproperty`, `callpropvoid`, `constructprop`) raise `:unresolved` for `src/sys/flash`.
- Class instantiation, closures, and type checks (`newclass`, `newfunction`, `astype`, `istype`, `in`, Alchemy domain memory opcodes) raise `:native` or `:refused`.
