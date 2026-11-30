# src/isa/mips: MIPS, the PS1's R3000A and the PS2's R5900

Package `ISA.MIPS`. One description of MIPS, instantiated per CPU **model**
on one abstract machine (the `mips` state struct). Each model is an ISA of
its own to the rest of the kit (`R3000A`, `R5900`): its own executor,
decoder, step, run loop, encoders and isel tiles, all made from the same
`defmips` forms. Both CPUs are guests (the PS1, the PS2's EE and IOP) and
both can be hosts: the PS2 can run the PS1's code, as its IOP does.
See [docs/isa.md](../../../docs/isa.md) for the general recipe.

* **Encodings:** generated from GNU binutils' opcode table [BINUTILS] by
  `tools/mipsgen` into `gen/opcodes.lisp` (committed): 501 encodings,
  152 of them the R3000A's (MIPS I), 439 the R5900's (MIPS III and the EE's
  MMI, VU0 macro mode, its FPU), each tagged with its models (`:in`). The
  same name can have different encodings in different models (`mult`, the
  `c.cond.s` compares).
* **Models** (`model.lisp`, `model/<name>.lisp`): every model file the
  build loads (`LPS3_MIPS_MODELS`, default `r3000a;r5900`) is a model of
  the build, because the PS2 needs both at once. Model-dependent forms
  (`mips-model-case`, `mips-feature-case`, `mips-model-value`, and helpers
  defined with `defmipsmacro`) are resolved when `defmips` expands, so each
  model's stored semantics are its own, and the generated C tests no model.
* **State** (`state.lisp`): the union of what the models architect: 64-bit
  GPRs (a 32-bit model keeps them zero-extended; a 64-bit one sign-extends
  32-bit results, so MIPS I code computes the same on both), the R5900's
  upper GPR halves, HI/LO and HI1/LO1, SA, pc/npc/nnpc for delay slots,
  the R3000A's load in flight, COP0, the R5900's FPU, COP2 data and control
  (GTE or VU0) and VU0's vector registers.

| File | What |
|---|---|
| `package.lisp` | `ISA.MIPS` and its exports |
| `model.lisp` | `defmipsmodel`, `defmipsmacro`, `mips-resolve`, `with-mips-model` |
| `state.lisp` | the `mips` struct; `(gpr n)`, `set-gpr`, `set-gpr32`, `set-gprx`, `xgpr`, `sgpr`, `reg32`, `set-gpr-load`; `mips-load`/`mips-store` (little-endian), `vaddr`; `branch-to`, `branch-target`, `nullify`, `link-address`; `raise` and the exception codes |
| `model/r3000a.lisp` | the PS1's CPU: MIPS I, 32-bit, `:load-delay`, `:gte` |
| `model/r5900.lisp` | the PS2's EE core: MIPS III, 64-bit, `:mmi`, `:pipe1`, `:fpu-single`, `:vu0` |
| `defmips.lisp` | `defmipsenc` (the table), `defmips` (semantics, per model) |
| `gen/opcodes.lisp` | the encodings (generated, do not edit) |
| `mips1.lisp` | MIPS I semantics, for every model, quoting [MIPSIV] |
| `exec.lisp` | per model `M-execute`, `M-decode`, `M-step`, `M-run`; `mips-fetch`, `mips-reset` |
| `enc.lisp` | per model `(M-enc/<name> field...)` (fields MSB first), `mips-emit32` |
| `asm.lisp` | `(mips-assemble model program origin)`, `mips-load-program` |

## Adding instructions

1. Check that the encoding is in `gen/opcodes.lisp` for the model (`:in`).
   An instruction no machine-readable source has (the GTE's commands) gets
   a hand-written `defmipsenc` beside its semantics, citing its source.
2. Write `(defmips name (:asm "mnemonic" operand...) (:doc "...") body)`,
   quoting the manual. Use the model helpers of `state.lisp` for anything
   whose meaning depends on the register width or the load delay, and
   `(:only :r5900)` or `mips-model-case` where a model differs. Load the file
   in `files.cmake` before `exec.lisp`.
3. Add sample values to `tests/isa/mips/sem.lisp` (in every model that has
   the instruction) and an independent assembler's word to `enc.lisp`.

## Regenerating

```sh
CPM_SOURCE_CACHE=$HOME/.cache/cpm cmake -S . -B build -DLPS3_REGEN=ON
cmake --build build --target mips-regen && git diff src/isa/mips/gen
```

A new model's target is added to `LPS3_MIPSGEN_ARGS`
(`tools/mipsgen/CMakeLists.txt`) as `name:ISA-level[:binutils CPU flag]`.
The test `mips_regen` (REGEN mode only) requires the committed file to
match a fresh run.
