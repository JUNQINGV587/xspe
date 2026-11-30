# src/isa/ppc: the Cell PPU (PowerPC 64 + VMX)

| File | Contents |
|---|---|
| `state.lisp` | the `ppu` struct (HLE contract; slots added at the end only) |
| `util.lisp` | `defisa ppu`, `defppu`, MSB-0 helpers (`msb-bit`, `msb-field`, `ppc-mask`, `rotl32x`), GPR/FPR/VR/CR/XER accessors, CR0 and XER CA/OV/SO updates, `branch-to`, `raise` |
| `alu.lisp` | fixed-point arithmetic, logical, compare, trap, rotate, shift |
| `branch.lisp` | b/bc/bclr/bcctr, CR logical, mcrf, mfocrf/mtocrf, mfspr/mtspr/mftb (time base `defhost`), sc, sync and cache hints |
| `ldst.lisp` | integer loads/stores (all widths, update, indexed, byte-reversed, multiple, string), reservations, dcbz, FP loads/stores |
| `sfp.lisp` | exact IEEE arithmetic on bit patterns (add, mul, fma, div, sqrt, conversions; 4 rounding modes; inexact/rounded/overflow/underflow) |
| `fpu.lisp` | scalar FP instructions and the FPSCR |
| `vmx.lisp` | VMX integer and float lanes, VSCR, vector loads/stores |
| `exec.lisp` | `ppu-execute`, `ppu-decode`, `ppu-step`, `ppu-run` |
| `asm.lisp` | compile-time assembler from the `:asm` specs, extended mnemonics |

Tests: `tests/isa/ppc/*.lisp` (assembled programs run through `ppu-step`, ECL
and ctil compared).

## Conventions

* **64-bit mode.** Results, CR0 and branch targets are 64-bit; effective
  addresses are 64-bit and memory takes them modulo 2^32.
* **npc.** `ppu-step` sets `npc = pc + 4`, executes, then `pc = npc`. Only a
  taken branch writes npc (`branch-to`). Link forms set LR to pc + 4.
* **Exceptions.** Not delivered: an instruction sets `(ppu-exc cpu)`
  (`+exc-trap+`, `+exc-illegal+`, `+exc-spr+`), pc stays at it, the caller
  decides and clears it.
* **Rc / OE / LK / AA** are fields of a single `definsn`; the assembler maps
  the suffixes `.`, `o`, `l`, `a`. Instructions with a fixed Rc bit
  (`andi.`, `stwcx.`) carry the dot in their name.
* **Undefined results** get fixed values: divide by zero/overflow -> 0;
  `mulhw` high word = sign extension; `mfocrf` other fields 0; `fctiw`
  high word = sign extension (as the Cell does); `mffs` high word 0; element loads leave the other elements unchanged.
* **Reservations** hold address and value; a store conditional succeeds if
  the 128-byte granule matches and memory still holds the value.
* **FPSCR** is exact with exceptions disabled: VX*, OX, UX (tiny before
  rounding and inexact), ZX, XX, FR, FI, FPRF, FX/VX/FEX summaries; NaN
  results per Book I (first NaN of A, B, C, quieted).
* **VMX floats**: round to nearest, no flags, NJ flushes denormal operands
  and results to zero of the same sign, NaN = first NaN of vA, vB, vC quieted,
  invalid -> 0x7FC00000. SAT is sticky in VSCR.
* **Assembler**: `(ppu-assemble program org)` / `(ppu-load-program program
  org)`; labels are symbols, branch operands labels or byte displacements,
  operands in assembler order (`(lwz 3 8 1)` is `lwz r3,8(r1)`).

## TODO

* FP with exceptions enabled (no FRT update, scaled results, interrupts),
  NI mode.
* `vrefp`, `vrsqrtefp`: the Cell's estimate values (now correctly rounded);
  `vexptefp`, `vlogefp`. (`fres` and `frsqrte` give the Cell's estimates.)
* Privileged instructions (`mfmsr`, `rfid`, `mtmsr`, SLB/TLB), `eciwx`/`ecowx`.
* `mcrxr` (not in 64-bit PowerISA) and other SPRs (CTRL, PIR, ...) as needed by
  the HLE.
