<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/isa/z80: the Zilog Z80

Package `ISA.Z80`. The Zilog Z80 8-bit CPU ([Z80UM], docs/refs.md), in its
guest role: main and alternate register sets, `IX` and `IY`, `I` and `R`,
unprefixed, `CB`, `DD`/`FD`, `DD CB`/`FD CB` and `ED` instruction groups,
block transfers/searches/I/O, NMI and interrupt modes 0, 1 and 2, with
T-state cycle counting.

## Files

| File | Contents |
|---|---|
| `package.lisp` | the `ISA.Z80` package |
| `state.lisp` | `z80` struct, flags, registers, control flow, `defmem` |
| `bus.lisp` | notinline `z80-bus-read8`, `z80-bus-write8`, `z80-io-read8`, `z80-io-write8` |
| `sem.lisp` | register pair/indexed helpers, flags, 8/16-bit ALU, DAA, rotates/shifts, block ops |
| `exec.lisp` | opcode decode (`CB`, `ED`, `DD`/`FD`, main), interrupts, `z80-step`, `z80-run`, `z80-reset` |

## Gaps

- Guest interpreter only (no host role or recompiler yet).
- Per-instruction T-state counting rather than per-M-cycle bus timing; WZ
  (MEMPTR) undocumented bits 5/3 on `BIT n,(HL)` and block flags are
  approximated.
