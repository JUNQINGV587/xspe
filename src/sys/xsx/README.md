<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# src/sys/xsx: Microsoft Xbox Series X (a skeleton)

**Future planning work.** Nothing of this machine is written yet. This README says what the
machine is, what xspe already has for it and where work can start. A build with
`-DXSPE_MACHINE=xsx` stops at configure time (`machine.cmake`) and names what is missing.

The facts below are from general knowledge and are not checked against a source yet; each
becomes a cited entry in `docs/refs.md` when the area that uses it is written (`CLAUDE.md`).
"To check" marks the ones most in doubt.

CPU status: the CPU is in xspe.

## The hardware

- CPU: AMD Zen 2, 8 cores at 3.8 GHz (x86-64)
- Memory: 16 GiB GDDR6
- GPU: AMD RDNA 2, 52 CUs
- OS: as the Xbox One's, a hypervisor and the game OS

## What xspe has for it

- `src/isa/x86` as a guest (the PS5's Zen 2: `src/sys/ps5`)
- `src/isa/rdna`: RDNA's encodings (the PS5's, a stub)

## What is missing, in order

1. The Xbox One's OS work first (`src/sys/xone`, a skeleton)
2. RDNA 2's shader semantics in `src/isa/rdna`
3. Direct3D 12 for Xbox and DirectStorage as HLE

## Quirks to keep in mind

- Close to the PS5 in hardware

## Inputs

- Game files and any keys (local only)
- No game, ROM, BIOS, firmware or key goes into git; tests take them through `xspe_test_input`
  (`tests/input.cmake`) or are left out (`docs/tests.md`).

## Where to start

- `docs/design.md`, "Guests, hosts and machines": what a machine area holds and how a build selects it
- `src/sys/ps5`: a stub machine on an existing guest (machine.cmake, package.lisp, main.lisp, README.md)
- `docs/isa.md`: how an ISA is described, for a CPU xspe does not have yet
- `docs/tests.md`: tests take their inputs through `xspe_test_input`, or are left out
- `CLAUDE.md`: describe, don't hack; refuse what is not described, by name; cite sources in `docs/refs.md`
- `docs/machines.md`: every machine and its state
