# src/isa/vax: the DEC VAX

Package `ISA.VAX`. One description of the VAX [VAXARM] [VAXHB]. Each CPU
model is a `defmodel` (`model/<name>.lisp`) and its own ISA on the one state
(`vax`), as for the 680x0. The build loads the models of `XSPE_VAX_MODELS`
(all by default). A model's differences are its features (the groups of
instructions it has in hardware) and properties, which ctil resolves when it
transpiles.

| Model | CPU | In hardware | Emulation exception | Reserved instruction |
|---|---|---|---|---|
| vax780 | VAX-11/780 | everything (G and H with the KU780 option) | - | - |
| vax780e | VAX-11/780, first microcode: floating errors are traps | as vax780 | - | - |
| uvax2 | MicroVAX II (78032 + 78132) | base, F D G, MOVC3/MOVC5 | other strings, CRC, decimal | H, octaword |
| vax8600 | VAX 8600 | everything | - | - |
| nvax | NVAX (VAX 6000-600, 7000 era) | base, F D G, strings | CRC, decimal | H, octaword |

The subsets are from memory of [VAXARM]'s chapter on them *(unverified)*,
as is every fact of this description: no copy of the manual was at hand.
Each file marks its facts so. Gap (named): the groups of uvax2 and nvax
are not the exact lists of the manual; they are kept as they are (the
maintainer's choice) until checked instruction by instruction.

A floating overflow, underflow or divide by zero is a fault on every model
but vax780e, where it is a trap (the property `:float-errors`, `fpu.lisp`).

## Files

| File | Contents |
|---|---|
| `package.lisp`, `model.lisp`, `model/*.lisp` | the package, the model properties and the subsets' groups, the models |
| `state.lisp` | R0-R15, the PSL (N Z V C and the other bits as fields), the stack pointers of each mode, the processor registers, exceptions, memory, the stack |
| `mmu.lisp` | P0, P1 and S0 page tables, 512-byte pages, protection codes, ACV and TNV faults, the accesses of a body |
| `defvax.lisp`, `gen/opcodes.lisp` | the opcodes (generated from binutils by `tools/vaxgen`), `defvax`: the operands evaluated in order, the subset of the model |
| `spec.lisp` | the operand specifiers: every addressing mode as one decoder driven by the access and data type |
| `alu.lisp` | moves, integer arithmetic and logic, conversions, shifts, EMUL/EDIV, INDEX |
| `flow.lisp` | branches, JMP/JSB/BSB/RSB, ACB/AOB/SOB, CASE, CALLG/CALLS/RET and the entry mask, PUSHR/POPR |
| `bits.lisp` | the variable-length bit fields and the branches on a bit |
| `queue.lisp` | INSQUE/REMQUE and the self-relative interlocked queues |
| `sys.lisp` | HALT BPT NOP XFC, CHMx and REI, MTPR/MFPR, PROBE, LDPCTX/SVPCTX, MOVPSL, BISPSW/BICPSW |
| `string.lisp` | the character string instructions and CRC: in LLE builds partial execution with PSL<FPD> and R0-R5, in HLE builds whole, each page translated before a byte moves |
| `decimal.lisp` | the packed decimal arithmetic, moves, comparisons, conversions with longwords, ASHP |
| `fpu.lisp` | the floating instructions on F, D, G and H, with core's DEC kit (`src/core/decflt.lisp`): the VAX's reserved operand, error and rounding rules |
| `exc.lisp` | exception and interrupt delivery through the SCB, change mode, the emulation frame |
| `exec.lisp` | the guest role: executor, decoder, fetch, step, run (`define-vax-cpu`) |
| `enc.lisp` | the host role's encoders: each opcode's bytes, a specifier's first byte |
| `cost.lisp` | each model's cycles per class of instruction (estimates, unverified), the host's prices from them |
| `asm.lisp` | `vax-assemble`: a two-pass assembler of forms, for the tests' programs |

## Use

`(vax-reset cpu pc sp)` starts a test program in kernel mode on the
interrupt stack at IPL 31 with memory management off. `(<model>-step cpu)`
and `(<model>-run cpu n)` run it. The machine asserts an interrupt with
`vax-irq` (its level, 16-31) and `vax-ivec` (the SCB offset of its vector).
`vax-stop` is 0 running, 1 halted (HALT), 2 refused (`vax-refused` names
why; `vax-unpred` names an UNPREDICTABLE case).

R15 is not kept in `vax-r`: the PC is `vax-pc` (the instruction) and
`vax-npc` (the next byte of the stream, which the specifiers advance).

## The boundary

The CPU only: the console, the clocks (ICCS, TODR as registers only),
the buses and their I/O space, the caches and the machine check are the
machine's.
