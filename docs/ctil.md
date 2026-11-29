# ctil

ctil (Clisp TranspILer) is the build-time tool that turns the description
into C99. It is C99 itself (`tools/ctil/src`).

| File | Role |
|---|---|
| `lisp.h` | Object model (conses, symbols, 512-bit integers, floats, strings, vectors, structs, hash tables, streams) and the GC interface |
| `ival.c` | Exact 512-bit integer arithmetic for transpile-time constants |
| `obj.c` | Cells, symbols, lists, errors, and the mark-and-sweep garbage collector |
| `reader.c` | The standard CL reader: `#+`/`#-` (features `:ctil`, `:lisp-ps3`), radix integers, backquote |
| `print.c` | `prin1` / `princ` |
| `eval.c` | The evaluator: special operators, non-local exits, lambda lists, multiple values |
| `builtin.c` | Built-in functions: numbers, lists, strings, hash tables, structs, `format`, streams |
| `lower.c` | Lowering of the static subset to C99 |
| `../lisp/prelude.lisp` | The standard CL macros and functions written in Lisp (`setf`, `loop`, `defstruct`, ...) |
| `../resolute/` | C99 implementations of the host interfaces, per platform |

## Memory

Every Lisp object is a cell of a mark-and-sweep heap. The roots are the
symbol table, registered static variables, and a conservative scan of the C
stack and registers. Strings, vectors, struct slots and hash arrays are
malloc'd and freed with their cell. The small integers -256..1023 are shared.
The evaluator caches macro expansions per form, and the cache is cleared at
each collection.

* `CTIL_GC_STATS=1` prints each collection.
* `CTIL_GC_STRESS=N` collects every N allocations (to test the GC).

## Usage

```
ctil --read FILE...                print every form read
ctil --eval [-P PRELUDE] FILE...   evaluate files after the prelude
ctil --emit OUT.c [-P PRELUDE] [-R unix,...] FILE...
                                   evaluate, then lower every function
                                   reachable from the entries to C99
```

## Lowering

* Integer typing is exact. Each expression gets `(unsigned-byte N)` or
  `(signed-byte N)`. Arithmetic under `(ldb (byte N P) ...)` or
  `(logand mask ...)` is lowered as wrapping C arithmetic. Other arithmetic
  that may exceed 64 bits becomes a checked operation that traps
  (`ps3rt.h`).
* Functions are specialized for the argument types at their call sites.
* Values computed at compile time (`defvar` initial values, constants) are
  emitted as static C data.
* Struct and array values are pointers to their storage; struct and array
  slots are embedded, so they cannot be replaced at run time. A struct with
  `:include` embeds its parent as the first member `base`.
* Types of `let` variables and `block` results grow until a fixpoint. An
  integer variable that keeps growing is widened to 64 bits. Expansions are
  memoised per form so that each pass sees the same forms.
* `&optional` and `&key` arguments are resolved at the call site.
* `(the (unsigned-byte N) x)` and `(the (signed-byte N) x)` compute `x`
  modulo 2^N: the assertion is trusted, as SBCL trusts it at safety 0. This
  is how `sext` stays cheap.
* A function whose value is always `nil` becomes a C `void` function.
* Unsigned values of 65 to 128 bits (v128 and exact wide results such as
  `(+ u64 u64)`) are `lps3_u128`; `wrap 128` and `ldb` over them are modular.
* Integer variables bound to constants and never assigned are propagated,
  and arithmetic on constants is folded (so `lane` positions are constant).
* Not yet: multiple values, closures, `flet`
  and `labels`, special bindings, `catch`/`throw`/`unwind-protect`.

### Resolutes

A resolute is a directory `tools/ctil/resolute/<name>/` with `<name>.h`,
which declares (or defines inline) every host function it provides as
`ctil_host_<name>` (a leading `host-` is dropped), and C files with the rest.
The generated C includes `ps3rt.h` and each selected resolute's header.
`unix` provides the console, the guest memory (4 GiB mapped at start-up), the
trap handler and `main`, which calls the entry `lps3_main`.
