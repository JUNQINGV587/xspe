# lisp-ps3 design

lisp-ps3 is a PlayStation 3 emulator. The PS3 is written down as one large
**machine behaviour description** in Common Lisp. That covers the Cell PPU and
SPUs, the MFC, the RSX, LV2 syscalls, the HLE firmware libraries, hooks, the
instruction match logic, and every bit of observable behaviour. A build-time
transpiler written in C99 (`lpc`) lowers that description statically to
efficient C99. The emulator binary contains no Lisp runtime.

```
lisp/**/*.lisp --lpc (C99, build time)--> build/gen/*.c --cc--> lisp-ps3
                    |                        ^
                    +-- resolutes -----------+  (unix, vulkan, sdl3: C99 inside transpiler/resolutes)
```

## Decisions

| Topic | Decision |
|---|---|
| Dialect | A strict subset of ANSI Common Lisp. Every file also loads in a real CL (ECL), which serves as a reference implementation for tests. |
| Compile time | `lpc` has its own evaluator: macros, `eval-when` and helper functions run at transpile time with full Lisp (lists, closures, symbols). |
| Run time | Static Lisp only: fixed-width integers, floats, structs, typed arrays, arenas. No conses, no GC, no tagged values. |
| Emission | C99. |
| AOT | One generic emulator. Its recompiler translates guest code at first launch into an on-disk cache of host machine code. |
| Host helpers | amd64 and SPIR-V are described in Lisp only as *encodings and selection rules*: helper code that lets `lpc` turn guest semantics into efficient host-code emitters at build time. Nothing models or emulates x86 or SPIR-V. |
| GPU | RSX programs become SPIR-V at run time through emitters that `lpc` builds from the RSX semantics and the SPIR-V helper. |
| Firmware | Entirely HLE. No PUP is needed. |
| Platform | The Lisp calls only abstract host interfaces (`defhost`). A resolute (a C99 directory in `transpiler/resolutes/`) implements them. Supported for now: `unix` (FreeBSD and Linux, amd64), `vulkan`, `sdl3`. |
| Licence | GPL-3.0-or-later. RPCS3 (GPL-2.0-only) is used only as a behaviour reference. No code is translated from it. |

## Integer semantics

CL integers have no bound; C integers do. `lpc` keeps the CL meaning exactly:

* Each integer expression gets a type `(signed-byte N)` or `(unsigned-byte N)`,
  from declarations, `deftype`s and width inference (`u32 + u32` -> `u33`).
* An expression wrapped in `(ldb (byte N 0) e)` or `(logand (1- (ash 1 N)) e)`
  is evaluated modulo 2^N. `+ - * logand logior logxor lognot ash`(left) under
  that wrapper are lowered as wrapping C arithmetic.
* An exact value wider than 64 bits that is not under a wrapper is a
  transpile-time error.

So the same source gives the same answers in ECL and in the generated C.

## Layout

```
transpiler/src      lpc: reader, evaluator, type inference, C emission
transpiler/resolutes  C99 platform implementations of the host interfaces
lisp/lpc            prelude macros used only by lpc (standard CL macros)
lisp/core           portable definitions shared by all machine files
lisp/host           defhost interface declarations
lisp/cell           PPU, SPU, MFC descriptions
tests               ctest: reader, evaluator vs ECL, lowered C vs ECL
```
