# The recompiler

`src/rec` (package `REC`) turns guest code into x86-64 machine code at run
time; its first guest is the PowerPC (the PS3's PPU). Nobody wrote a translation rule for it: the emitters are made at build
time from the isel plans ([isel.md](isel.md)), and an instruction without a
plan calls the interpreter. So coverage only changes speed, never results.

| File | What |
|---|---|
| `regmap.lisp` | the register map mechanism: `define-regmap` installs a guest's table, checks it at build time, makes the run-time tables |
| `ppcx86m.lisp` | the PowerPC guest's table (the first half of the pair's glue: before `emit.lisp`) |
| `hosts.lisp` | the code cache as host interfaces (`host-code-reset`, `host-code-commit`) |
| `emit.lisp` | placing guest registers in host registers; trampolines; interpreter calls |
| `gen.lisp` | `gen-emitter`: a run-time emitter from an isel plan |
| `block.lisp` | translating blocks, the block table |
| `ppcx86.lisp` | the PowerPC guest's glue (it makes `REC` use `ISA.PPC`): `define-ppu-emitters` and the decode dispatch, its state offsets, the `rec_step` entry, `host-code-run`, `rec-run`, `rec-run-one`, the scheduler's step |

Everything but `ppcx86m.lisp` and `ppcx86.lisp` (the pair PowerPC/x86-64,
loaded by `src/rec/files.cmake` for a build with that guest and host) is
guest-neutral. A guest
provides `rec-native`, `rec-ends-block-p`, `rec-hook-p`, `rec-fetch` (its
instruction word), `rec-gpr-off`, `rec-pc-off`, `rec-npc-off` (offsets in its
state struct) and `rec-step-address` (its one-instruction interpreter entry for an instruction word,
which returns true when the block must be left), and declares
`host-code-run` with its state type (the C takes a `void *`).

Another CPU host needs its own versions of the x86-specific parts
(`regmap.lisp`, `emit.lisp`, `gen.lisp`); [isa.md](isa.md), "As a host",
lists the interface they implement.

Translating guest code block by block into a code cache, with a fallback
to the interpreter, is the classic dynamic binary translator design
[QEMU05]; what differs here is that the emitters are derived from the isel
plans ([isel.md](isel.md), [refs.md](refs.md)).

## From plan to emitter

`(ppu-x86-tilings)` gives, for each PPU instruction it can cover, the
cheapest plan of x86-64 forms (priced by the build's cost model, verified
against the PPU semantics on random inputs) and its *guards*: the tests on
the instruction's fields under which the plan holds. The plans assume
`rc = oe = 0` and nonzero, distinct register fields; `ppu-guards` changes each
assumption in turn and keeps the ones that change what the instruction
writes, giving `(= rc 0)`, `(/= ra 0)` and so on.

`define-ppu-emitters` (`gen.lisp`) turns each plan into a static-subset
function, lowered by ctil to C:

```lisp
(rec-native/add insn emit)   ; -> t, or nil when a guard fails
```

With `emit` it writes the plan's forms for the decoded instruction through
`x86-emit` / `x86-emit-mem` (the encoder generated from the SDM); without, it
counts the guest registers the instruction would use. A plan is a tree; the
generated code walks it in post order:

| Plan node | Code |
|---|---|
| guest register leaf | `(rec-gpr-in ra)`: its alias, or a scratch register loaded from the state |
| 64-bit constant leaf | `(rec-const-in v)`: `MOV r64, imm64` into a scratch register |
| immediate leaf | the value, as the form's immediate |
| form | `(rec-dest want rwin o1 o2)` picks the result register, then the form is emitted with each operand in its encoding role (reg, r/m, vvvv, imm) |
| memory form | the r/m is `[r9 + addr]`, the address register a child |

The form's operand list (from the SDM) says which role each plan child has.
Two-address forms (`ADD dest, src` reads `dest`) get their first input copied
into the result register first; `rec-dest` never makes that copy clobber
another input. The root's register becomes the guest destination
(`rec-gpr-out`); a store has none.

`rec-native` dispatches on `ppu-decode`'s index, so it decodes exactly as the
interpreter does.

## Host registers

The PPU's map is the table in `ppcx86m.lisp` (`define-regmap`), so changing a
role is a one-line change; build-time checks keep the roles apart and keep `rsp` out.

| Register | Role |
|---|---|
| `r9` | guest memory: the unix resolute maps the 4 GiB effective address space flat, so its base is a one-level page table; a guest access at `a` is `[r9 + (wrap 32 a)]` |
| `r10` | the runtime context: the PPU state struct (`src/isa/ppc/state.lisp`) |
| `r11`–`r15` | the block's hot guest GPRs |
| `xmm0` | pinned scratch for forms that need a fixed vector operand |
| `xmm1`–`xmm15` | hot guest vector registers (VMX/FPR; no emitter uses them yet) |
| `rax rcx rdx rsi rdi r8 rbx rbp` | scratch, taken in this order, dead at the end of each guest instruction; `rax` and `rdi` are also the call sequence's |

**Assumption, to confirm:** the request named `%r10` both as the runtime
pointer and as the first of the hot aliases (`%r10, %r11, ..., %r15`). Here
`r10` is only the runtime pointer, and the aliases are `r11`–`r15`.

**Hot registers** are chosen per block: the translator's first pass counts
how often the block's native instructions use each guest GPR, and the most
used ones (two uses at least) get the aliases. A register used once gains
nothing from an alias (its load at block entry costs what the direct load
does), and a block is short, so counting is cheap and fits the block better
than a static choice (`r1`, `r2`, `r3` ...) would. Other guest registers live
in the state struct, addressed off `r10`.

## Blocks and trampolines

A block is the straight run of guest instructions from its address to the
first that may change the flow of control (one that writes `npc`), at most
64. An HLE thunk or `sc` only ever starts a block, so a run loop that
dispatches those itself (the scheduler's) sees each one first. A block is a
function `uint32_t block(ppu *cpu, uint8_t *mem)` returning the number of
guest instructions it ran:

```
exit:   [add rsp, 8]; pop ...; ret         <- early exits jump back here
entry:  push the SysV callee-saved registers the block uses; [sub rsp, 8]
        mov r10, rdi; mov r9, rsi
        mov alias, [r10 + gpr]             each hot guest GPR
        ... the guest instructions ...
        mov [r10 + gpr], alias             each alias written
        pc = npc = the next guest address; eax = instructions run
        [add rsp, 8]; pop ...; ret
```

The stack stays 16-byte aligned for calls. An instruction without native code
becomes an **interpreter call**: the aliases written so far are stored, `pc`
is set, `r9` and `r10` are pushed (SysV: they, `r11` and all of `xmm` are
caller-saved), and the instruction's own interpreter entry is called with
the state and the instruction word (`rec_step_<index>`, one per PPU
instruction, made by `define-ppu-steps`; `rec-step-address` picks it at
translation time). It does what `ppu-step` does with the decoding done
already, and returns true when the block must be left (an exception, or the
instruction went elsewhere than the next one): the block then returns with
that instruction counted. Otherwise the aliases are reloaded, since the
interpreter may have written any guest register. A direct call per
instruction is one the host predicts: going through `ppu-step`'s decoding
switch (an indirect jump) made GTA SA 1.5 times slower (118 against 178 M
instructions/s).

Struct offsets and the addresses of the step entries are host facts only the lowered C
knows: `(slot-offset ppu gpr)` and `(entry-address rec-step/add)`
(`src/core/native.lisp`) lower to `offsetof()` and to the entry's address; a
Lisp running the description, which runs no machine code, gets 0.

## The code cache

`hosts.lisp` declares it; the unix resolute implements it: a 64 MiB region
mapped read-execute, whose pages are made read-write for a copy and
read-execute again after it (W^X, FreeBSD and Linux amd64). Blocks are keyed
by guest address in a direct-mapped table of 65536 slots. A replaced block
stays in the region until it is full, when everything is dropped. Guest code
is assumed not to change once run (there is no invalidation yet;
`rec-reset` drops every block).

ECL and `ctil --eval` cannot run machine code, so the reference
implementation of `host-code-run` interprets the guest instructions the block
was made from, with the block's exit rules. That is what the code must do,
and it is the reference the C, whose blocks are real x86-64, is checked
against (golden output, and ECL under `LPS3_ECL_ORACLE`).

## Running

* `(rec-run cpu stop max)` is a drop-in for `(ppu-run cpu stop max)` with the
  same contract. It enters a block only when `stop` is not inside it and the
  block fits in what is left of `max`, and steps the interpreter otherwise.
* `(rec-run-one cpu stop max)` runs one block (or one instruction).
* The HLE scheduler's `sched-slice` runs ordinary instructions through
  `sched-step` (`src/sys/ps3/lv2/sched.lisp`: one `ppu-step`). When `src/sys/ps3/lv2` is in the
  build, `src/rec` redefines it to run a block within the slice's budget;
  `*rec-enabled*` 0 keeps the interpreter.

## Coverage

45 of the 72 PPU instructions with one GPR result, or a store and nothing
else, have native code (znver4 prices):

| PPU | x86-64 |
|---|---|
| add, addi, addis, subf, neg | ADD, SUB, NEG |
| mulli, mullw, mulld | IMUL (mullw: MOVSXD both, IMUL) |
| and, or, xor, ori, xori, oris, xoris, nand, nor, eqv, andc, orc | the logic forms, NOT |
| extsb, extsh, extsw | MOVSX, MOVSXD |
| lbz(x), lwz(x), ld(x), lwa(x) | ADD r32 (the address), MOVZX / MOVBE (+ MOVSXD) from `[r9 + addr]` |
| stb(x), sth(x), stw(x), std(x) | ADD r32, MOV r/m8 / MOVBE to `[r9 + addr]` |
| lhbrx, lwbrx, ldbrx, sthbrx, stwbrx, stdbrx | plain MOVZX / MOV loads and stores |

Everything else, and any covered instruction outside its guards (`add.`,
`addo`, `addi rt,0,si` ...), calls the interpreter. On the disc run below,
48% of the instructions translated are native.

## Tests

| Test | What |
|---|---|
| `rec_enc` | each emitter's bytes decoded with `x86-decode` and compared with its plan (the plan's forms in order, only moves between), with and without hot registers, aliased operands, the guards, the trampolines (golden output) |
| `rec_diff` | 50 programs (two written, 48 random: covered instructions with random fields, `rc`/`oe` set at times, other integer instructions, loads and stores around `r31`, forward branches, `sc`) run by `ppu-run` and by `rec-run` from the same state, compared in full (GPRs, FPRs, VRs, CR, XER, LR, CTR, pc, npc, the exception, the data), also with budgets and stops inside blocks; the C (real x86-64) against golden output (and ECL under the oracle) |
| `rec_disc` | GTA San Andreas booted in the compiled program and run with the scheduler, interpreted and recompiled: both stop at the first HLE function without a body after 1214665 instructions, and reach the same state after 200 M instructions past the stubs (11 threads) |
| `rec_bench` | times the interpreter and the recompiler (prints) |

## Speed

Compiled C (`-O2`), FreeBSD amd64, the interpreter being the lowered
`ppu-step`:

| Run | Interpreter | Recompiled | |
|---|---|---|---|
| `rec_bench` alu: 47 M covered instructions, 25 an iteration | 185 ms | 45 ms | x4.1 |
| `rec_bench` sum: 1.3 M, loads, a compare and a branch | 6 ms | 4 ms | x1.3 |
| `rec_disc` level 2: 200 M instructions of GTA SA, 11 threads | 2722 ms | 2191 ms | x1.24 |

The disc gains least: its blocks are short (about 5 instructions), each ends
with an interpreter call for its branch, and each is entered from the
scheduler's loop.

## Next

* branches ending blocks natively (b, bl, blr, bctr; bc needs flags as tile
  operands: CMP/TEST then CMOVcc/Jcc), and then block chaining without the
  run loop;
* instructions with several results (update forms, CR0 with `rc = 1`,
  XER.CA), compares into CR fields;
* rotates and masks, shifts, high multiplies, divisions (isel.md);
* writing back only the aliases an interpreted instruction reads;
* invalidation on guest code writes (`icbi`, stores into translated pages);
* the vector aliases (`xmm1`–`xmm15`) for FPR/VMX plans.
