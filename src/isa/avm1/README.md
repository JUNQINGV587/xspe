# src/isa/avm1: ActionScript 1/2 (AVM1)

Package `ISA.AVM1`. ActionScript 1 and 2 bytecode as a guest ISA, from [SWF19] chapters 4 and 5 (`docs/refs.md`).

## Files

| File | Contents |
| --- | --- |
| `optab.lisp` | The AVM1 ActionRecord opcode table (SWF 3 through SWF 7). |
| `state.lisp` | Tagged operand stack, 256 registers, call frames, constant pool, guest heap object model, normalized `defisa`/`defregs`/`defcontrol`/`defmem`/`defexceptions`. |
| `defavm1.lisp` | `defavm1` macro binding each opcode byte to its semantics. |
| `stack.lisp` | Stack manipulation, `ActionPush` (all 10 value types), `ActionConstantPool`, `ActionStoreRegister`. |
| `arith.lisp` | SWF 4 numeric and SWF 5+ typed arithmetic, bitwise operations, comparisons, strings. |
| `flow.lisp` | Branches, `ActionDefineFunction`/`ActionDefineFunction2`, calls and returns. |
| `object.lisp` | Variables, objects, arrays, and Flash host/timeline natives. |
| `exec.lisp` | Variable-length ActionRecord length decoder, executor, step and run loop. |
| `asm.lisp` | Compile-time AVM1 assembler and minimal `FWS` SWF wrapper for tests. |

## Gaps

- Multi-byte string actions (`ActionMB*`), `ActionWith`, `ActionTry`, `ActionDelete`, `ActionEnumerate*`, `ActionCastOp`, `ActionImplementsOp`, and `ActionExtends` raise `:refused`.
- Flash Player timeline, display, and host actions (`ActionTrace`, `ActionPlay`, `ActionStop`, `ActionGotoFrame*`, `ActionGetProperty`, `ActionSetProperty`, `ActionGetTime`, `ActionRandomNumber`) raise `:native` or `:unresolved` for `src/sys/flash`.
