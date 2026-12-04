# src/isa/jvm: the Java Virtual Machine

Package `ISA.JVM`. The bytecode of the Java Virtual Machine as a guest ISA, from the specification [JVMS21]
(docs/refs.md). The JVM is a stack machine. The description keeps it a stack machine: each instruction pops its
operands and pushes its result, as the specification says. The opcode table gives each stack effect as data, so
that a matcher can turn the stack code into register code. Nobody translates the stack code by hand.

## Files

| File | Contents |
| --- | --- |
| `optab.lisp` | The opcode table: the 202 standard opcodes, the 12 wide forms and the 3 reserved opcodes. Each row has the operands and the stack effect, written by hand from [JVMS21] chapters 6 and 7 and compared with chapter 7. |
| `model.lisp`, `model/*.lisp` | The models: the editions of the specification (`jdk102`, `se6`, `se7`, `se8`, `se9`, `se17`, `se21`), each its own ISA on one state (as `src/isa/m6502`). `XSPE_JVM_MODELS` selects them. |
| `state.lisp` | The state of one thread: the slots of the frames, `lp`, `sp`, `fl`, `pc`, the constant pool and the method. It also gives the object model in guest memory (objects, class, method and field records, the run-time constant pool) and the exception codes. |
| `defjvm.lisp` | `defjvm`: a body over the stack effect of its row. The operands are read at fixed offsets from `sp`, and the result is written at a fixed offset. |
| `stack.lisp` | The constants, the loads and stores of locals, the stack instructions and `iinc`. |
| `arith.lisp` | The arithmetic, logic, shifts, conversions and comparisons of int, long, float and double. Java's `%` of floats is not the IEEE remainder: it is a rule around `frem`. |
| `flow.lisp` | The branches, `goto`, `jsr` and `ret`, `tableswitch` and `lookupswitch`. A switch reads its padding and tables from the code in memory. |
| `exec.lisp` | For each model: the executor, the decoder, the step and the run loop. Also the length of an instruction. |
| `asm.lisp` | An assembler with Lisp forms (Jasmin-like), for the tests. |

## The instruction word

The decoder reads 48 bits: the opcode and the five bytes after it, big-endian. The longest instruction of fixed
length is `wide iinc` (6 bytes). The `wide` forms are instructions of their own (`WIDE-ILOAD` and the others),
with the opcode `#xC4` and the opcode that `wide` modifies. `tableswitch` and `lookupswitch` read their padding and
their tables from the code. The padding aligns to the start of the method's code (`cb`).

## Values

An `int`, a `float`, a reference or a `returnAddress` is one 32-bit slot. A `long` or a `double` is two slots. The
low word is in the first slot (the specification leaves the order to the implementation). Floats are bit patterns
(`docs/float.md`). Null is 0.

## Gaps

- No verifier. The description assumes verified code: the stack depth at each pc is a constant, and each slot
  holds a value of the kind that the instruction reads. Unverified code cannot write out of the slot array, because
  each slot index wraps at 65536.
