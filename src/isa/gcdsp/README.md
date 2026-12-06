<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/gcdsp: the GameCube DSP

Package `ISA.GCDSP`. The audio DSP of the GameCube, which the Wii and the Wii U keep: a 16-bit DSP with
two spaces of 16-bit words, instruction memory (IRAM, IROM) and data memory (DRAM, the coefficients, the
hardware registers), two 40-bit and two 32-bit accumulators, a 40-bit product, four address registers
with their index and wrapping registers, and four hardware stacks [GCDSPUM]. A guest of the machines
that will use it (`src/sys/gc`, `wii`, `wiiu`); its tests load it in every build (docs/isa.md).

Its encodings are not written by hand: `tools/gcdspgen` (C99, run only with `-DXSPE_REGEN=ON`) reads
Duddie's *GameCube DSP User's Manual* [GCDSPUM], whose LaTeX source is pinned in `cpmfile.json` as
`gcdsp-manual` (version 0.1.8, at Dolphin's commit `288da38d`, SHA-512), and writes `gen/opcodes.lisp`,
which is committed. The manual is GFDL-1.2-or-later, a licence `CLAUDE.md` does not list for code, so
the generator takes only facts from it: each opcode's bit pattern, its assembler syntax and which flags
it writes. The semantics are written here from the manual's operations, and where the manual says
nothing, from Dolphin's interpreter [DOLPHINDSP], read as a facts reference and never translated.

| File | What |
|---|---|
| `state.lisp` | `defisa gcdsp` (16-bit words) and `gcdspx` (the extended opcodes, 8 bits); the state, its registers, control flow, refusals; the memories and their map, the hardware registers' hooks |
| `defgcdsp.lisp` | `defgcdspenc`, `defgcdspext` (the generated table), `defgcdsp`, `defgcdspx` (the semantics on it) |
| `gen/opcodes.lisp` | 131 opcodes and 25 extended opcodes: encoding, second word, extension width, syntax, flags (generated) |
| `regs.lisp` | accumulators, the product, flags, conditions, the address registers' wrapping, the stacks, the registers by number |
| `alu.lisp`, `mul.lisp`, `move.lisp`, `flow.lisp` | the opcodes' semantics |
| `ext.lisp` | the extended opcodes, their pending writes, the or of a register both opcodes write |
| `exec.lisp` | the executors and decoders, an opcode's length, requests (exceptions and interrupts), reset, step and run |
| `asm.lisp` | `gcdsp-assemble`: programs for tests, at compile time |

Regenerate: `cmake -S . -B build -DXSPE_REGEN=ON && cmake --build build --target gcdsp-regen`; the test
`gcdsp_regen` (REGEN mode) requires an identical file.

## The machine's side

The DSP's ROMs (IROM, the coefficients) and IRAM's contents come from the machine (the console's, by
DMA); nothing of them is in the tree. A read or write of a hardware register (`#xFxxx`) calls
`gcdsp-ifx-read` or `gcdsp-ifx-write`, which the machine defines again (declared `notinline`); here they
refuse. The machine requests an exception with `gcdsp-request` (level 1 stack overflow, 3-5 the
accelerator, 7 the external interrupt from the CPU) and reads `gcdsp-halt` (HALT). `gcdsp-reset` is the
DSP's reset. The accelerator, the mailboxes and DMA are the machine's.

## Refusals

What is not described stops the step and is named in `gcdsp-refused`, with the address or word in
`gcdsp-faddr`: an encoding no opcode has (1715 of the 65536 words), a fetch or read where the map has
no memory, a write to the coefficients or to unmapped memory, a stack pushed past its depth (call 8,
data 4, loop 4: the manual's) or popped empty, a hardware register with no machine to answer.

## The manual's flags and Dolphin's

The semantics compute the flags as Dolphin's interpreter does. Its table and the manual's agree but in
three opcodes, which `tests/isa/gcdsp/flags.lisp` checks by name (every other cell agrees):

| Opcode | The manual's table | Dolphin and here |
|---|---|---|
| MOV | S32 cleared | S32 from the value moved |
| TSTPROD | S32 cleared | S32 from the product |
| ORC | no flag written | TB S32 S AZ from the result, O and C cleared, as ANDC and XORC |

## Not described yet, and where it differs from the manual

* A main opcode and its extended opcode writing one register: the manual gives the two values or'd.
  Here the main opcode's writes to the accumulators are marked as they happen (`wmask`), so the or is
  exact for the one case it can happen ('L and 'LN into an accumulator word the main opcode writes).
* The stacks' overflow: the manual raises STOVF (level 1) and does not say what the stack then holds;
  here the step is refused instead, naming the stack. Dolphin keeps 32 entries and raises nothing.
* The product's parts after a multiply follow Dolphin (`prod.m2` cleared), whose comment says the
  hardware's parts behave otherwise in ways no microcode needs.
* No cycle counts yet, and no host role (no isel tiles, no recompiler).
