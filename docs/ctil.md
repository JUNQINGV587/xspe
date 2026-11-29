# ctil

ctil (Clisp TranspILer) is the build-time tool that turns the description
into C99. It is C99 itself (`tools/ctil/src`).

| File | Role |
|---|---|
| `lisp.h` | Object model (conses, symbols, 256-bit integers, floats, strings, vectors, structs, hash tables, streams) |
| `ival.c` | Exact 256-bit integer arithmetic for transpile-time constants |
| `reader.c` | The standard CL reader: `#+`/`#-` (features `:ctil`, `:lisp-ps3`), radix integers, backquote |
| `print.c` | `prin1` / `princ` |
| `eval.c` | The evaluator: special operators, non-local exits, lambda lists, multiple values |
| `builtin.c` | Built-in functions: numbers, lists, strings, hash tables, structs, `format`, streams |
| `lower.c` | Lowering of the static subset to C99 (in progress) |
| `../lisp/prelude.lisp` | The standard CL macros and functions written in Lisp (`setf`, `loop`, `defstruct`, ...) |
| `../resolute/` | C99 implementations of the host interfaces, per platform |

## Usage

```
ctil --read FILE...                print every form read
ctil --eval [-P PRELUDE] FILE...   evaluate files after the prelude
```

## Lowering (in progress)

* Integer typing is exact. Each expression gets `(unsigned-byte N)` or
  `(signed-byte N)`. Arithmetic under `(ldb (byte N P) ...)` or
  `(logand mask ...)` is lowered as wrapping C arithmetic. Other arithmetic
  that may exceed 64 bits becomes a checked operation that traps
  (`ps3rt.h`).
* Functions are specialized for the argument types at their call sites.
* Values computed at compile time (`defvar` initial values, constants) are
  emitted as static C data.
