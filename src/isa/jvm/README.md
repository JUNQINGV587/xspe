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
| `array.lisp` | The heap (a bump allocator, no collector), `newarray`, `anewarray`, `multianewarray`, the array loads and stores, `arraylength`, and the assignability test of the supertype lists. |
| `object.lisp` | `ldc`, the field accesses, the invocations and returns (frames entered and left), `new`, `checkcast`, `instanceof`, `athrow`, the monitors, and the delivery of an exception through the exception tables. |
| `exec.lisp` | For each model: the executor, the decoder, the step and the run loop. Also the length of an instruction. |
| `asm.lisp` | An assembler with Lisp forms (Jasmin-like), for the tests. Also whole class files (`jvm-class-bytes`). |

## The instruction word

The decoder reads 48 bits: the opcode and the five bytes after it, big-endian. The longest instruction of fixed
length is `wide iinc` (6 bytes). The `wide` forms are instructions of their own (`WIDE-ILOAD` and the others),
with the opcode `#xC4` and the opcode that `wide` modifies. `tableswitch` and `lookupswitch` read their padding and
their tables from the code. The padding aligns to the start of the method's code (`cb`).

## Values

An `int`, a `float`, a reference or a `returnAddress` is one 32-bit slot. A `long` or a `double` is two slots. The
low word is in the first slot (the specification leaves the order to the implementation). Floats are bit patterns
(`docs/float.md`). Null is 0.

## The runtime

The instructions that name a class, a field or a method read the run-time constant pool (`state.lisp`). While an
entry is 0, the instruction raises `:unresolved` with the index and writes nothing else. A runtime (the HLE layer,
`src/sys/jvm`) resolves the entry and runs the instruction again. A native method raises `:native`. Without a
runtime the thread stops there, and the code names the reason. So the HLE layer can be taken away, and the
instructions stay described.

## Exceptions

An instruction raises a kind of `defexceptions jvm` and writes nothing else (`docs/norm.md`, topic 3). After the
instruction, the step delivers it (`deliver`, `object.lisp`): an exception of the virtual machine becomes an
instance of the class in `xcls`, and the exception tables are searched from the current frame outward
([JVMS21] 2.10). An exception that no frame catches halts the thread (`+halt-uncaught+`). The other kinds stay
pending for the runtime: `:unresolved`, `:native`, `:monitor-block`, `:refused` and `:illegal`.

## Checks

The test class `JvmTest` (`tests/isa/jvm/jvmtest.lisp`) is written as Lisp forms and assembled by `asm.lisp` into a
class file. No `.class` file is in git. To check it against a JDK, write the bytes of `(jvm-class-bytes :se21
*jvmtest*)` to a scratch directory as `JvmTest.class` and run `java -cp . JvmTest`. With the local java 26 the
output is the same as the output of `jvm_prog`. `javap -v` gives the same methods and maximums as `jvm_clsread`.
The semantics are from the specification, not from a JDK.

## Gaps

- No verifier. The description assumes verified code: the stack depth at each pc is a constant, and each slot
  holds a value of the kind that the instruction reads. Unverified code cannot write out of the slot array, because
  each slot index wraps at 65536.
- No garbage collector. A full heap is refused with `+refuse-no-heap+`, not an `OutOfMemoryError` (the maintainer
  chose this).
- The constructor of an exception that the virtual machine throws is not run: its message and stack trace are null
  (the maintainer chose this).
- Class initialization (`<clinit>`) and the checks of resolution are the runtime's.
- `invokedynamic`: one call site for each constant pool entry. [JVMS21] 5.4.3.6 has one for each instruction: two
  `invokedynamic` instructions with the same entry share one call site here, and so one bootstrap result (the
  maintainer chose this).
- `ldc2_w` of a dynamic constant is refused (`+refuse-ldc-kind+`).
- `invokespecial` and `invokevirtual` with the same Methodref entry: the runtime resolves the entry for one of them.
- One thread. A monitor that another thread owns raises `:monitor-block` for a scheduler that is not written.

## Not described

- picoJava-II (Sun's Java processor) is not a model, and it is not planned (the maintainer chose this). Its extended
  opcodes and its stack cache are not described.
