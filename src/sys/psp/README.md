<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/psp: Sony PlayStation Portable (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=psp` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the Allegrex is a model of `src/isa/mips` (`allegrex`); its VFPU is in part (its functions,
random generator, colour conversions and matrix prefixes are refused by name).

## The hardware

- CPU: Allegrex (MIPS32 R4000-class with some MIPS32 R2 instructions) at up to 333 MHz, with an FPU and the VFPU (128 single-precision vector registers)
- A second Allegrex: the Media Engine
- GPU: the GE (fixed function, display lists)
- Memory: 32 MiB (64 MiB on the 2000 and later)

## What xspe has for it

- `src/isa/mips`: models `r3000a`, `r5900`, `vr4300`, `rsp`, and `allegrex`, the PSP's CPU with its FPU
  (`src/isa/mips/README.md`, "The Allegrex")

## What is missing, in order

1. The rest of the VFPU (a large ISA of its own: matrices, prefixes, its own encodings)
2. The kernel as HLE by NID (as the Vita's, `src/sys/vita/hle`): the PRX/ELF loader, threads, IO, the display, the GE's lists
3. The GE as a guest GPU

## Quirks to keep in mind

- VFPU prefixes change the next instruction's operands
- Executables are often encrypted (~PSP): decryption needs keys (local only)

## Inputs

- Keys for encrypted executables, game images (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
