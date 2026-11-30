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
  `c.cond.s` compares). The PS1 GTE's 22 command encodings, which binutils
  lacks, are written by hand in `gte.lisp` from [PSXSPX].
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
| `mips1.lisp` | MIPS I semantics, for every model, quoting [MIPSIV] and [PSXSPX] |
| `cop0r3k.lisp` | the R3000A's coprocessor 0 (mfc0, mtc0, rfe, the absent coprocessors 1 and 3), `r3000a-take-exception`, `r3000a-interrupt`, `r3000a-sys-step`/`-run`, `r3000a-reset` (loaded when `r3000a` is a model) |
| `gte.lisp` | the R3000A's coprocessor 2, the PS1's GTE: registers, moves, the 22 commands and their encodings (loaded when `r3000a` is a model) |
| `exec.lisp` | per model `M-execute`, `M-decode`, `M-step`, `M-run` (and `M-execute-w` for the load delay); `mips-fetch`, `mips-reset` |
| `enc.lisp` | per model `(M-enc/<name> field...)` (fields MSB first), `mips-emit32` |
| `asm.lisp` | `(mips-assemble model program origin)`, `mips-load-program` |

## The R3000A (the PS1's CPU)

What is described, from [MIPSIV], [R3000] and [PSXSPX] (docs/refs.md):

* **MIPS I, complete** (`mips1.lisp`): every MIPS I instruction the PS1
  has. One body per instruction for both models; written for the R3000A
  only: `mult`/`multu` (the R5900's encodings have an `rd`) and `lwr` (a
  64-bit CPU keeps the register's high half on a partial `lwr`), which the
  R5900's description adds itself. Undefined results are the R3000A's
  ([PSXSPX]: division by zero, -2^31/-1). Address errors set BadVaddr.
* **The load delay slot, exactly** (`exec.lisp`): the load in flight lands
  after the next instruction unless that one writes the same register
  (known statically: `r3000a-execute-w`'s leaves return the register each
  instruction's semantics write), a second load replaces the first,
  `lwl`/`lwr` merge with the value in flight (`gpr-inflight`), and an
  exception lets it land. mfc0/mfc2/cfc2 are delayed the same way. `bd` is
  set for the slot of any branch, `bt` when it was taken (Cause.BD/BT).
* **Coprocessor 0** (`cop0r3k.lisp`): SR, Cause, EPC, BadVaddr, PRId, TAR
  and the debug registers (stored), mtc0's writable bits, rfe, the
  coprocessor unusable cases, the exception entry and interrupts (with the
  GTE-command quirk). A machine steps with `r3000a-sys-step` and drives
  Cause.IP (bit 10: the interrupt controller); HLE uses `r3000a-step` and
  `mips-exc` itself.
* **The GTE** (`gte.lisp`): the 64 registers with their read/write
  quirks, mfc2/cfc2/mtc2/ctc2/lwc2/swc2, bc2f/bc2t, SR.CU2, and RTPS RTPT
  NCLIP OP DPCS INTPL MVMVA NCDS CDP NCDT NCCS CC NCS NCT SQR DCPL DPCT
  AVSZ3 AVSZ4 GPF GPL NCCT with sf/lm/mx/v/cv, the 44-bit MAC checks,
  saturation, FLAG, and the UNR division. The command encodings are
  hand-written `defmipsenc` lines (`:in (:r3000a)`) beside them; the generic
  `c2` decodes only command numbers the GTE lacks. The commands are
  functions, not covered by isel.

Tests (`tests/isa/mips`): `mips_enc1` (the new words against llvm-mc,
decoded back), `mips_sem1` (sample values, both models), `mips_delay` and
`lower_mips_delay` (the load delay), `mips_cop0`, `mips_gte` (values from
[PSXSPX]'s formulas and tables), `mips_gtediff` and `mips_cpudiff` (with
their `lower_` twins: random GTE commands and random programs against
xps1emu's gte.c and cpu.c built on the host from `LPS3_XPS1EMU_DIR`; the
differences found are psxe's, listed in `cpudiff.c`), `mips_disc` (a PS1
disc's boot executable decoded and run, `LPS3_TEST_PS1_DISC`).

Not described yet: the debug breakpoints (BPC/BDA/DCIC are stored, never
raised), bus errors (the machine's memory map raises them), cache
isolation (SR.Isc, the machine's stores), timing (the GTE's and the
multiplier's cycles, the GTE's store delay, SR.CU2's 2-cycle delay), and
unused instruction fields: the decoder takes binutils' encodings, which
require them zero, while the R3000A ignores them ([PSXSPX] "Illegal
Opcodes"; compiled code has them zero, the Vib-Ribbon executable has none
set).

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
