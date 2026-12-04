# src/sys/jvm - the HLE runtime of the Java Virtual Machine

Package `SYS.JVM` (uses `CL`, `CORE`, `LIB` and `ISA.JVM`). The instructions of `src/isa/jvm` stop at what they
leave to a runtime: a constant pool entry that is not resolved (`:unresolved`) and a native method (`:native`).
This layer takes these stops. Remove it, and the instructions stay as they are: they stop there.

| File | Contents |
|---|---|
| `link.lisp` | The built-in classes (`Object`, `String`, `System`, `PrintStream`, and the Throwables that the virtual machine throws). One class file, read by `src/lib/jclass.lisp`, loaded and linked: its run-time constant pool, fields, methods, exception tables and vtable. The first frame of `main`. |
| `rt.lisp` | Resolution of `Class`, `String`, `Fieldref`, `Methodref` and `InterfaceMethodref` entries. The natives: `Object.<init>` and `PrintStream.println` of a `String`, an `int`, a `long`, a `boolean`, a `char` and of nothing. The run loop `rt-run` and `rt-report`. |

## Use

```lisp
(put-table +rt-cf+ bytes 0 size)                ; the class file in guest memory
(when (and (= (rt-load size 65) 1) (= (rt-start cpu) 1))
  (rt-run :se21 cpu budget))
(rt-report cpu)                                  ; an uncaught exception, or why it stopped
```

The second argument of `rt-load` is the newest major version of the model ([JVMS21] 4.1). A class file of a newer
version stops with `class file version`.

## Stops

When the runtime cannot do a thing, it stops with a named reason (`+RT-...+` in `link.lisp`) and an argument. It
does not guess. The test `jvm_prog` shows the stop of the model `jdk102` on a class file of version 49.

## Gaps

- One class file only. A superclass must be a built-in class. No interfaces of its own.
- The static initializer (`<clinit>`, [JVMS21] 5.5) is not run: a class that has one stops.
- No array class by name (`[I` in a `Class` entry), no `java.lang.Class` objects (`ldc` of a class).
- `MethodHandle`, `MethodType`, `Dynamic` and `InvokeDynamic` entries are not resolved.
- The bytes of a string's modified UTF-8 are taken as Latin-1.
- The catch types of an exception table are resolved when the class is linked, not when an exception is thrown.
- No collector. A full heap stops the runtime.
- One thread.
